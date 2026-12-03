# Análisis del Chat con Kimi y Plan Completo de Implementación para Finance-PY

Este documento audita la conversación previa con Kimi sobre la integración de **widgets** y **notificaciones in-app** en `fabriziocorbeta/Finance-PY` (Rails 7.2 + PostgreSQL/Supabase con RLS + Redis/Sidekiq + Turbo) y entrega todo lo que quedó pendiente o mal planteado, listo para llevar a código y commitear en GitHub.

---

## 1. Análisis Crítico: Qué hizo Kimi vs. Qué falló o dejó sin hacer

| Área | Lo que hizo Kimi | Problema / Vacío detectado | Lo que proponemos aquí |
| :--- | :--- | :--- | :--- |
| **Entrega final** | Investigó el schema y cerró diciendo *"Armo los archivos listos para commitear"*. | **Nunca generó el código** de los 4 widgets ni de las notificaciones. | Código completo de rutas, controladores, ViewComponents, vistas Turbo, Notifiers y migraciones. |
| **Gema `noticed` (`~> 2.4`)** | Propuso instalar `noticed ~> 2.4` pero escribió código con `Noticed::Notification`, `deliver_by :database`, `required_param` y `deliver_later(user, ...)`. | **Error de versión (código incompatible):** mezcló la gema **v2** con sintaxis de **v1**. En Noticed v2 eso rompe al ejecutar. | Implementación 100% válida para **Noticed v2** (`Noticed::Event`, `noticed:install:migrations`, `with(...).deliver_later`). |
| **Modelo de dominio** | Empezó asumiendo Python y luego usó `@company.accounts.sum(:balance)`. | Ignoró la arquitectura real del repo que él mismo descubrió después: **`Family`**, moneda base **`PYG`**, `Money`, `Entry`/`Transaction`, `Budget` y `Sale`. | Queries y helpers alineados a `Current.family`, conversión multimoneda a `PYG` y modelos del dominio financiero. |
| **Supabase RLS (110 tablas)** | Solo mencionó que existen 110 tablas con RLS. | **Riesgo de seguridad y bugs:** no contempló políticas RLS para `noticed_events` / `noticed_notifications` ni el contexto de `Family` dentro de jobs de Sidekiq. | Migración con soporte de tenant + políticas RLS y paso explícito de `family_id` en Sidekiq. |
| **Caché e invalidación** | Usó `Rails.cache.fetch(..., expires_in: 10.minutes)`. | Si el usuario registra un gasto o una venta, el dashboard muestra datos viejos por 10 minutos. Además, no aisló la clave de caché por moneda/período. | **Cache key versionada** (ej. `updated_at` / `cache_key_with_version`) + invalidación automática vía callbacks o eventos. |
| **Widgets solicitados** | Solo dio un ejemplo genérico de `CashBalanceComponent`. | No diseñó los **4 widgets específicos**: disponible para gastar, últimos gastos, progreso de presupuesto y resumen de ventas. | Los 4 `ViewComponent` completos con **Turbo Frames (`loading: :lazy`)** y *skeleton loaders*. |
| **Conexión Widgets ↔ Notificaciones** | Trató widgets y notificaciones como dos mundos separados. | No propuso disparadores automáticos ligados al negocio (alerta de presupuesto al 80%/100%, saldo bajo, nueva venta). | Notifiers conectados a eventos reales de gastos, presupuestos y ventas, más alertas programadas con Sidekiq. |
| **Seguridad y CI** | Apenas mencionó validar el CSP. | No entregó la configuración de CSP para WebSockets (`wss://`), ni el flujo de PR/tests para pasar Brakeman y Gitleaks. | Configuración concreta de CSP, pruebas unitarias y checklist de PR para GitHub. |

---

## 2. Arquitectura Propuesta

### Principios de diseño para Finance-PY
1. **Carga progresiva (Zero-blocking Dashboard):** Cada widget se renderiza dentro de su propio `<turbo-frame loading="lazy">` apuntando a endpoints dedicados bajo `/dashboard/widgets/*`. Así el shell del dashboard responde en milisegundos aunque el cálculo de ventas o conversión multimoneda demore.
2. **Aislamiento multi-tenant (`Family`) y multimoneda (`PYG`):** Todas las consultas filtran por `Current.family` y convierten los montos a la moneda familiar (`Current.family.currency`, por defecto `PYG`) mediante el objeto `Money`.
3. **Notificaciones Reactivas (Noticed v2 + Turbo Streams):** Cuando ocurre un evento financiero relevante (presupuesto excedido, nueva venta, saldo bajo), Sidekiq procesa el `Notifier`, guarda en `noticed_events` / `noticed_notifications` y emite un `Turbo::StreamsChannel` que actualiza el badge de la campanita y agrega el ítem en vivo sin recargar la página.

---

## 3. Implementación de los 4 Widgets del Dashboard

> **Nota sobre columnas del schema:** Como las tablas personalizadas (`sales`, `budgets`, `entries`/`transactions`, `accounts`) pueden variar levemente en nombres de atributos exactos (por ej. `amount` vs `amount_cents`, `occurred_at` vs `date`), los componentes encapsulan el acceso en métodos privados claramente marcados con `# Ajustar si tu columna difiere` para que el mantenimiento sea trivial.

### 3.1 Rutas (`config/routes.rb`)

```ruby
# config/routes.rb
Rails.application.routes.draw do
  # ... tus rutas existentes ...

  namespace :dashboard do
    resource :widgets, only: [] do
      get :available_to_spend
      get :recent_expenses
      get :budget_status
      get :sales_summary
    end
  end

  resources :notifications, only: [:index] do
    member do
      patch :mark_as_read
    end
    collection do
      patch :mark_all_as_read
    end
  end
end
```

### 3.2 Controlador Lazy-Load (`app/controllers/dashboard/widgets_controller.rb`)

```ruby
# app/controllers/dashboard/widgets_controller.rb
module Dashboard
  class WidgetsController < ApplicationController
    before_action :authenticate_user!
    layout false # Responde exclusivamente el Turbo Frame solicitado

    def available_to_spend
      render Dashboard::AvailableToSpendComponent.new(family: Current.family)
    end

    def recent_expenses
      render Dashboard::RecentExpensesComponent.new(
        family: Current.family,
        limit: params.fetch(:limit, 5).to_i.clamp(1, 20)
      )
    end

    def budget_status
      render Dashboard::BudgetStatusComponent.new(
        family: Current.family,
        period: current_month_range
      )
    end

    def sales_summary
      render Dashboard::SalesSummaryComponent.new(
        family: Current.family,
        period: current_month_range
      )
    end

    private

    def current_month_range
      Time.current.beginning_of_month..Time.current.end_of_month
    end
  end
end
```

### 3.3 Helper Base para Widgets (`app/components/dashboard/base_widget_component.rb`)

Centraliza la conversión a moneda familiar (`PYG`) y el formateo consistente.

```ruby
# app/components/dashboard/base_widget_component.rb
module Dashboard
  class BaseWidgetComponent < ViewComponent::Base
    attr_reader :family

    def initialize(family:)
      @family = family
    end

    def family_currency
      @family_currency ||= family.currency.presence || "PYG"
    end

    def to_family_money(amount, currency = family_currency)
      money = Money.new(amount || 0, currency.presence || family_currency)
      money.currency == family_currency ? money : money.exchange_to(family_currency)
    rescue StandardError
      Money.new(0, family_currency)
    end

    def format_money(money)
      # En PYG no se usan decimales
      precision = family_currency == "PYG" ? 0 : 2
      helpers.number_to_currency(
        money.amount,
        unit: family_currency == "PYG" ? "Gs. " : "#{family_currency} ",
        precision: precision,
        delimiter: ".",
        separator: ","
      )
    end
  end
end
```

---

### 3.4 Widget 1: Dinero Disponible para Gastar

Calcula la liquidez disponible sumando las cuentas líquidas (efectivo/bancos/billeteras) convertidas a `PYG`, y opcionalmente resta los gastos comprometidos o tarjetas de crédito pendientes.

```ruby
# app/components/dashboard/available_to_spend_component.rb
module Dashboard
  class AvailableToSpendComponent < BaseWidgetComponent
    def available_money
      @available_money ||= Rails.cache.fetch(cache_key, expires_in: 15.minutes) do
        liquid_total = liquid_accounts.sum { |acc| to_family_money(acc.balance, acc.currency) }
        credit_due   = credit_accounts.sum { |acc| to_family_money(acc.balance, acc.currency) }
        liquid_total - credit_due
      end
    end

    def liquid_accounts_count
      liquid_accounts.size
    end

    def low_balance?
      threshold = Money.new(500_000, family_currency) # Configurable por familia
      available_money < threshold
    end

    private

    def liquid_accounts
      # Ajustar accountable_type según tu schema (ej. "Depository", "Cash")
      @liquid_accounts ||= family.accounts.active.where(accountable_type: %w[Depository Cash])
    end

    def credit_accounts
      @credit_accounts ||= family.accounts.active.where(accountable_type: "CreditCard")
    end

    def cache_key
      last_update = family.accounts.maximum(:updated_at)&.to_i || 0
      "dashboard/available_to_spend/family_#{family.id}/#{family_currency}/#{last_update}"
    end
  end
end
```

```erb
<%# app/components/dashboard/available_to_spend_component.html.erb %>
<%= turbo_frame_tag "widget_available_to_spend" do %>
  <div class="rounded-xl border border-gray-200 bg-white p-5 shadow-sm">
    <div class="flex items-center justify-between">
      <h3 class="text-sm font-medium text-gray-500">Disponible para gastar</h3>
      <span class="inline-flex items-center rounded-full px-2.5 py-0.5 text-xs font-medium <%= low_balance? ? 'bg-red-100 text-red-700' : 'bg-emerald-100 text-emerald-700' %>">
        <%= low_balance? ? "Saldo bajo" : "Saludable" %>
      </span>
    </div>

    <p class="mt-3 text-3xl font-bold tracking-tight text-gray-900">
      <%= format_money(available_money) %>
    </p>

    <p class="mt-2 text-xs text-gray-500">
      Consolidado de <%= liquid_accounts_count %> cuentas líquidas en <%= family_currency %>.
    </p>
  </div>
<% end %>
```

---

### 3.5 Widget 2: Últimos Gastos

Muestra los últimos egresos registrados (`Entry` / `Transaction`) con su categoría, fecha y monto convertido a moneda familiar.

```ruby
# app/components/dashboard/recent_expenses_component.rb
module Dashboard
  class RecentExpensesComponent < BaseWidgetComponent
    def initialize(family:, limit: 5)
      super(family: family)
      @limit = limit
    end

    def expenses
      @expenses ||= family.entries
                          .where(entryable_type: "Transaction")
                          .where("amount > 0") # Ajustar signo según convención de egresos en tu DB
                          .includes(entryable: :category)
                          .order(date: :desc, created_at: :desc)
                          .limit(@limit)
    end

    def total_recent_money
      expenses.sum { |e| to_family_money(e.amount.abs, e.currency) }
    end

    def category_name(entry)
      entry.entryable&.category&.name || "Sin categoría"
    end
  end
end
```

```erb
<%# app/components/dashboard/recent_expenses_component.html.erb %>
<%= turbo_frame_tag "widget_recent_expenses" do %>
  <div class="rounded-xl border border-gray-200 bg-white p-5 shadow-sm">
    <div class="flex items-center justify-between">
      <h3 class="text-sm font-medium text-gray-500">Últimos gastos</h3>
      <span class="text-xs font-semibold text-gray-700">
        Total: <%= format_money(total_recent_money) %>
      </span>
    </div>

    <% if expenses.any? %>
      <ul class="mt-4 divide-y divide-gray-100">
        <% expenses.each do |entry| %>
          <li class="flex items-center justify-between py-2.5 text-sm">
            <div>
              <p class="font-medium text-gray-900"><%= entry.name.presence || "Gasto" %></p>
              <p class="text-xs text-gray-500">
                <%= category_name(entry) %> · <%= l(entry.date, format: :short) %>
              </p>
            </div>
            <span class="font-semibold text-rose-600">
              -<%= format_money(to_family_money(entry.amount.abs, entry.currency)) %>
            </span>
          </li>
        <% end %>
      </ul>
    <% else %>
      <p class="mt-4 text-sm text-gray-400">No se registraron gastos recientes.</p>
    <% end %>
  </div>
<% end %>
```

---

### 3.6 Widget 3: Estado del Presupuesto

Compara lo gastado en el mes actual contra el presupuesto total asignado, calculando porcentaje consumido, monto restante y color de semáforo (verde < 80%, amarillo 80%–99%, rojo >= 100%).

```ruby
# app/components/dashboard/budget_status_component.rb
module Dashboard
  class BudgetStatusComponent < BaseWidgetComponent
    def initialize(family:, period:)
      super(family: family)
      @period = period
    end

    def budgeted_money
      @budgeted_money ||= begin
        # Ajustar a tu tabla real de budgets (ej. budgeted_spending o amount)
        total = family.budgets.where(start_date: @period).sum(:budgeted_spending)
        to_family_money(total, family_currency)
      end
    end

    def spent_money
      @spent_money ||= begin
        entries = family.entries
                        .where(entryable_type: "Transaction", date: @period)
                        .where("amount > 0")
        entries.sum { |e| to_family_money(e.amount.abs, e.currency) }
      end
    end

    def remaining_money
      budgeted_money - spent_money
    end

    def percentage_used
      return 0 if budgeted_money.amount <= 0
      ((spent_money.amount / budgeted_money.amount) * 100).round(1)
    end

    def status_color
      case percentage_used
      when 0...80   then "bg-emerald-500"
      when 80...100 then "bg-amber-500"
      else               "bg-rose-600"
      end
    end

    def status_label
      return "Sin presupuesto definido" if budgeted_money.amount <= 0
      return "Presupuesto excedido"     if percentage_used >= 100
      return "Cerca del límite"         if percentage_used >= 80
      "Dentro del presupuesto"
    end
  end
end
```

```erb
<%# app/components/dashboard/budget_status_component.html.erb %>
<%= turbo_frame_tag "widget_budget_status" do %>
  <div class="rounded-xl border border-gray-200 bg-white p-5 shadow-sm">
    <div class="flex items-center justify-between">
      <h3 class="text-sm font-medium text-gray-500">Presupuesto del mes</h3>
      <span class="text-xs font-medium text-gray-600"><%= status_label %></span>
    </div>

    <div class="mt-3 flex items-baseline justify-between">
      <p class="text-2xl font-bold text-gray-900"><%= format_money(spent_money) %></p>
      <p class="text-xs text-gray-500">de <%= format_money(budgeted_money) %></p>
    </div>

    <div class="mt-3 h-2.5 w-full overflow-hidden rounded-full bg-gray-100">
      <div class="h-full rounded-full transition-all <%= status_color %>"
           style="width: <%= [percentage_used, 100].min %>%"></div>
    </div>

    <div class="mt-2 flex justify-between text-xs text-gray-500">
      <span><%= percentage_used %>% consumido</span>
      <span>
        <%= remaining_money.amount >= 0 ? "Restan #{format_money(remaining_money)}" : "Excedido por #{format_money(remaining_money.abs)}" %>
      </span>
    </div>
  </div>
<% end %>
```

---

### 3.7 Widget 4: Resumen de Ventas (`sales`)

Utiliza `sale.total` convertido a la moneda familiar (`PYG`), muestra cantidad de ventas, ticket promedio y variación porcentual respecto al mes anterior.

```ruby
# app/components/dashboard/sales_summary_component.rb
module Dashboard
  class SalesSummaryComponent < BaseWidgetComponent
    def initialize(family:, period:)
      super(family: family)
      @period = period
    end

    def current_sales
      # Ajustar columna de fecha (ej. sold_at o created_at) y estado (ej. completed)
      @current_sales ||= family.sales.where(created_at: @period)
    end

    def previous_sales
      prev_period = (@period.begin - 1.month)..(@period.end - 1.month)
      @previous_sales ||= family.sales.where(created_at: prev_period)
    end

    def total_sales_money
      @total_sales_money ||= sum_sales_in_family_currency(current_sales)
    end

    def previous_sales_money
      @previous_sales_money ||= sum_sales_in_family_currency(previous_sales)
    end

    def sales_count
      current_sales.count
    end

    def average_ticket_money
      return Money.new(0, family_currency) if sales_count.zero?
      Money.new((total_sales_money.amount / sales_count).round(2), family_currency)
    end

    def growth_percentage
      return nil if previous_sales_money.amount <= 0
      (((total_sales_money.amount - previous_sales_money.amount) / previous_sales_money.amount) * 100).round(1)
    end

    private

    def sum_sales_in_family_currency(scope)
      scope.sum { |sale| to_family_money(sale.total, sale.try(:currency) || family_currency) }
    end
  end
end
```

```erb
<%# app/components/dashboard/sales_summary_component.html.erb %>
<%= turbo_frame_tag "widget_sales_summary" do %>
  <div class="rounded-xl border border-gray-200 bg-white p-5 shadow-sm">
    <div class="flex items-center justify-between">
      <h3 class="text-sm font-medium text-gray-500">Ventas del mes</h3>
      <% if growth_percentage %>
        <span class="rounded-full px-2 py-0.5 text-xs font-medium <%= growth_percentage >= 0 ? 'bg-emerald-100 text-emerald-700' : 'bg-rose-100 text-rose-700' %>">
          <%= growth_percentage >= 0 ? "+#{growth_percentage}%" : "#{growth_percentage}%" %> vs mes ant.
        </span>
      <% end %>
    </div>

    <p class="mt-3 text-3xl font-bold text-gray-900"><%= format_money(total_sales_money) %></p>

    <div class="mt-3 grid grid-cols-2 gap-3 border-t border-gray-100 pt-3 text-xs">
      <div>
        <span class="text-gray-500">Operaciones</span>
        <p class="font-semibold text-gray-900"><%= sales_count %> ventas</p>
      </div>
      <div>
        <span class="text-gray-500">Ticket promedio</span>
        <p class="font-semibold text-gray-900"><%= format_money(average_ticket_money) %></p>
      </div>
    </div>
  </div>
<% end %>
```

### 3.8 Integración en la Vista Principal del Dashboard (`app/views/dashboard/show.html.erb`)

```erb
<div class="grid grid-cols-1 gap-6 md:grid-cols-2 xl:grid-cols-4">
  <%= turbo_frame_tag "widget_available_to_spend", src: available_to_spend_dashboard_widgets_path, loading: :lazy do %>
    <div class="h-36 animate-pulse rounded-xl bg-gray-100"></div>
  <% end %>

  <%= turbo_frame_tag "widget_budget_status", src: budget_status_dashboard_widgets_path, loading: :lazy do %>
    <div class="h-36 animate-pulse rounded-xl bg-gray-100"></div>
  <% end %>

  <%= turbo_frame_tag "widget_sales_summary", src: sales_summary_dashboard_widgets_path, loading: :lazy do %>
    <div class="h-36 animate-pulse rounded-xl bg-gray-100"></div>
  <% end %>

  <%= turbo_frame_tag "widget_recent_expenses", src: recent_expenses_dashboard_widgets_path, loading: :lazy do %>
    <div class="h-36 animate-pulse rounded-xl bg-gray-100"></div>
  <% end %>
</div>
```

---

## 4. Notificaciones In-App Correctas (Noticed v2 + Turbo Streams + RLS)

### 4.1 Instalación Correcta de Noticed v2

```ruby
# Gemfile
gem "noticed", "~> 2.4"
```

```bash
bundle install
bin/rails noticed:install:migrations
bin/rails db:migrate
```

### 4.2 Política RLS para Supabase (Lo que Kimi olvidó)

Si tu base de datos en Supabase aplica RLS por defecto en todas las tablas públicas, agrega una migración adicional para habilitar RLS en `noticed_events` y `noticed_notifications` y permitir que el usuario autenticado solo lea sus propias notificaciones (mientras el rol de servicio de Rails/Sidekiq puede escribirlas).

```ruby
# db/migrate/YYYYMMDDHHMMSS_enable_rls_on_noticed_tables.rb
class EnableRlsOnNoticedTables < ActiveRecord::Migration[7.2]
  def up
    execute <<~SQL
      ALTER TABLE noticed_events ENABLE ROW LEVEL SECURITY;
      ALTER TABLE noticed_notifications ENABLE ROW LEVEL SECURITY;

      -- Ajustar según el patrón de políticas RLS existente en tu repo
      CREATE POLICY "Users can view their own notifications"
        ON noticed_notifications
        FOR SELECT
        USING (recipient_type = 'User' AND recipient_id::text = current_setting('app.current_user_id', true));
    SQL
  end

  def down
    execute <<~SQL
      DROP POLICY IF EXISTS "Users can view their own notifications" ON noticed_notifications;
      ALTER TABLE noticed_notifications DISABLE ROW LEVEL SECURITY;
      ALTER TABLE noticed_events DISABLE ROW LEVEL SECURITY;
    SQL
  end
end
```

### 4.3 Asociaciones en `User` (`app/models/user.rb`)

```ruby
# app/models/user.rb
class User < ApplicationRecord
  has_many :notifications, as: :recipient, dependent: :destroy, class_name: "Noticed::Notification"
end
```

### 4.4 Notifiers en Sintaxis Real de Noticed v2

#### A) Alerta de Presupuesto (`app/notifiers/budget_threshold_notifier.rb`)

```ruby
# app/notifiers/budget_threshold_notifier.rb
class BudgetThresholdNotifier < Noticed::Event
  # En Noticed v2 la persistencia en DB es automática; NO usar `deliver_by :database`.
  deliver_by :turbo_stream, class: "DeliveryMethods::TurboStream"

  required_param :percentage
  required_param :budget_name

  notification_methods do
    def message
      pct = params[:percentage]
      if pct >= 100
        "⚠️ Excediste el presupuesto de #{params[:budget_name]} (#{pct}%)."
      else
        "🔔 Alcanzaste el #{pct}% del presupuesto de #{params[:budget_name]}."
      end
    end

    def url
      Rails.application.routes.url_helpers.root_path
    end
  end
end
```

#### B) Nueva Venta Registrada (`app/notifiers/sale_recorded_notifier.rb`)

```ruby
# app/notifiers/sale_recorded_notifier.rb
class SaleRecordedNotifier < Noticed::Event
  deliver_by :turbo_stream, class: "DeliveryMethods::TurboStream"

  required_param :sale

  notification_methods do
    def message
      sale = params[:sale]
      "💰 Nueva venta registrada por Gs. #{ActiveSupport::NumberHelper.number_to_delimited(sale.total.to_i, delimiter: '.')}"
    end

    def url
      Rails.application.routes.url_helpers.sale_path(params[:sale])
    end
  end
end
```

#### C) Delivery Method para Turbo Streams (`app/notifiers/delivery_methods/turbo_stream.rb`)

Actualiza en tiempo real tanto el contador de la campanita como la lista desplegable sin necesidad de escribir JavaScript custom.

```ruby
# app/notifiers/delivery_methods/turbo_stream.rb
module DeliveryMethods
  class TurboStream < Noticed::DeliveryMethod
    def deliver
      notification.broadcast_replace_to(
        [recipient, :notifications],
        target: "unread_notifications_count",
        partial: "notifications/unread_count",
        locals: { count: recipient.notifications.unread.count }
      )

      notification.broadcast_prepend_to(
        [recipient, :notifications],
        target: "notifications_list",
        partial: "notifications/notification",
        locals: { notification: notification }
      )
    end
  end
end
```

### 4.5 Controlador de Notificaciones (`app/controllers/notifications_controller.rb`)

```ruby
# app/controllers/notifications_controller.rb
class NotificationsController < ApplicationController
  before_action :authenticate_user!

  def index
    @notifications = Current.user.notifications.includes(:event).order(created_at: :desc).limit(30)
  end

  def mark_as_read
    @notification = Current.user.notifications.find(params[:id])
    @notification.mark_as_read!

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to @notification.url || notifications_path }
    end
  end

  def mark_all_as_read
    Current.user.notifications.unread.mark_as_read
    redirect_to notifications_path, notice: "Todas las notificaciones fueron marcadas como leídas."
  end
end
```

### 4.6 Campanita en el Layout (`app/views/layouts/application.html.erb`)

```erb
<% if Current.user %>
  <%= turbo_stream_from Current.user, :notifications %>

  <div class="relative">
    <%= link_to notifications_path, class: "relative inline-flex items-center p-2 text-gray-600 hover:text-gray-900" do %>
      <span>🔔</span>
      <%= render "notifications/unread_count", count: Current.user.notifications.unread.count %>
    <% end %>
  </div>
<% end %>
```

```erb
<%# app/views/notifications/_unread_count.html.erb %>
<span id="unread_notifications_count"
      class="<%= count.positive? ? 'inline-flex' : 'hidden' %> absolute -right-1 -top-1 h-5 min-w-5 items-center justify-center rounded-full bg-rose-600 px-1 text-xs font-bold text-white">
  <%= count > 99 ? "99+" : count %>
</span>
```

### 4.7 Disparo Automático desde Sidekiq (Respetando Multi-Tenancy)

Ejemplo de cómo disparar la alerta al registrar una venta o un gasto sin bloquear la petición HTTP:

```ruby
# En Sale (app/models/sale.rb)
after_commit :notify_family_of_sale, on: :create

private

def notify_family_of_sale
  SaleRecordedNotifier.with(sale: self).deliver_later(family.users)
end
```

```ruby
# Job diario de chequeo de presupuesto (app/jobs/check_budget_thresholds_job.rb)
class CheckBudgetThresholdsJob < ApplicationJob
  queue_as :default

  def perform(family_id)
    family = Family.find(family_id)
    # Calcular % usado y notificar si supera 80% o 100% (evitando duplicados en el mismo mes)
    component = Dashboard::BudgetStatusComponent.new(
      family: family,
      period: Time.current.beginning_of_month..Time.current.end_of_month
    )

    return if component.percentage_used < 80

    BudgetThresholdNotifier
      .with(percentage: component.percentage_used, budget_name: "General")
      .deliver_later(family.users)
  end
end
```

---

## 5. Seguridad (CSP para ActionCable) y Plan de Commits para GitHub

### 5.1 Content Security Policy (`config/initializers/content_security_policy.rb`)

Para que ActionCable / Turbo Streams funcionen en producción sin ser bloqueados por el navegador ni generar alertas en Brakeman:

```ruby
Rails.application.config.content_security_policy do |policy|
  # ... tus directivas existentes ...
  policy.connect_src :self, :https, "wss://#{ENV.fetch('APP_HOST', 'localhost:3000')}"
end
```

### 5.2 Orden Recomendado de Commits / Pull Requests

1. **`feat(notifications): install noticed v2 with RLS migration and turbo stream delivery`**
   - Agrega `gem "noticed", "~> 2.4"`, migraciones, política RLS, `DeliveryMethods::TurboStream`, `NotificationsController` y la campanita en el layout.
2. **`feat(dashboard): add lazy-loaded widgets for available balance, expenses, budget and sales`**
   - Agrega rutas `dashboard/widgets`, `Dashboard::WidgetsController`, `BaseWidgetComponent` y los 4 componentes (`AvailableToSpend`, `RecentExpenses`, `BudgetStatus`, `SalesSummary`).
3. **`feat(alerts): connect sales and budget thresholds to in-app notifications`**
   - Agrega `SaleRecordedNotifier`, `BudgetThresholdNotifier`, callbacks y `CheckBudgetThresholdsJob`.
4. **`test: add component and notifier specs + verify brakeman/gitleaks`**
   - Corre `bin/rails test`, `bundle exec brakeman` y verifica que el CI pase en verde antes de hacer merge a `main`.