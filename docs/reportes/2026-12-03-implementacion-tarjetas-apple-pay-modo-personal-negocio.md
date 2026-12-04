# Reporte de Implementación y Auditoría QA: Tarjetas de Crédito PY, Apple Pay / iOS Shortcuts y Modo Personal + Negocio

**Fecha:** 2026-12-03  
**Alcance:** Fase 1 (Tarjetas de Crédito PY), Fase 2 (Apple Pay + iOS Shortcuts) y Fase 2B (Modo Personal + Negocio + Consolidado)

---

## 1. Resumen de lo implementado

### Fase 1 — Tarjetas de Crédito Paraguay (Wallet + Ciclos + Cuotas + Simulador)
- **Migración y esquema:** [db/migrate/20261203210000_enhance_credit_cards_for_paraguay.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/db/migrate/20261203210000_enhance_credit_cards_for_paraguay.rb) y [db/structure.sql](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/db/structure.sql) amplían precisión monetaria (`19,4`) en `available_credit`, `minimum_payment`, `annual_fee` y agregan `credit_limit`, `closing_day`, `due_day`, `issuer_code`, `card_network`, `card_theme`, `wallet_card_name`, `usage_label`, `usage_label_type` (default `"personal"`), `show_chip` (default `true`), `installment_plans` (`jsonb`), `usage_history` (`jsonb`) e índice parcial `index_credit_cards_on_family_id_and_wallet_card_name`.
- **Catálogo y modelos:**
  - [app/models/bank_catalog.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/models/bank_catalog.rb): 12 bancos paraguayos (`itau_py`, `sudameris`, `ueno`, `bnf`, `interfisa`, `continental`, `familiar`, `gnb`, `basa`, `atlas`, `coomecipar`, `bancop`) e internacionales (`amex`, `chase`, `bofa`, `citi`, `mercury`, `wise`, `custom`), redes (`visa`, `mastercard`, `amex`, `cabal`, `dinelco`, `diners`, `discover`, `other`) y temas visuales (`issuer`, `issuer_default`, `obsidian`, `midnight`, `emerald`, `crimson`, `sapphire`, `amber`, `violet`, `gold`, `platinum`, `slate`).
  - [app/models/credit_card.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/models/credit_card.rb): validaciones de ciclo/límite/catálogo, normalización, `credit_limit_money`, `used_credit_money`, `calculated_available_credit_money`, `utilization_percentage`, historial automático `record_usage_label_change`, sincronización `sync_account_financial_scope` y CRUD de `installment_plans` con `InstallmentPlanRecord` y `InstallmentPlanError`.
  - [app/models/credit_card/statement_cycle_calculator.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/models/credit_card/statement_cycle_calculator.rb): cálculo de ciclo con clamping para meses cortos/febrero, `days_until_closing`, `next_due_date`, `cycle_spend_by_currency` (multi-moneda excluyendo transferencias), `closed_statement_balance` y `best_day_advice`.
  - [app/models/credit_card/installment_projector.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/models/credit_card/installment_projector.rb): proyección mensual de cuotas (hasta `MAX_MONTHS = 24`) por tarjeta y por familia con filtro `financial_scope`.
  - [app/models/credit_card/payoff_simulator.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/models/credit_card/payoff_simulator.rb): comparación pago total vs. pago mínimo con protección contra amortización negativa (`TRAPPED_CAP_MONTHS = 120`) y resumen familiar filtrado por `financial_scope`.
- **Controladores, vistas, Stimulus y API:**
  - [app/controllers/credit_cards_controller.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/controllers/credit_cards_controller.rb), [app/controllers/credit_card_installment_plans_controller.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/controllers/credit_card_installment_plans_controller.rb) y [app/controllers/api/v1/credit_card_installment_plans_controller.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/controllers/api/v1/credit_card_installment_plans_controller.rb).
  - Vistas en `app/views/credit_cards/` (`index.html.erb`, `_wallet_card.html.erb`, `_form.html.erb`, `_overview.html.erb`, `tabs/_overview.html.erb`, `_installment_plans_section.html.erb`), 19 SVGs en `app/assets/images/banks/` (incluyendo `mercury.svg` y `wise.svg`) y controlador Stimulus [app/javascript/controllers/credit_card_wallet_controller.js](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/javascript/controllers/credit_card_wallet_controller.js).
  - Specs OpenAPI en [spec/requests/api/v1/credit_card_installment_plans_spec.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/spec/requests/api/v1/credit_card_installment_plans_spec.rb), [spec/requests/api/v1/accounts_spec.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/spec/requests/api/v1/accounts_spec.rb) y [spec/swagger_helper.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/spec/swagger_helper.rb).

### Fase 2 — Apple Pay + iOS Shortcuts
- **API Key dedicada:** [app/models/api_key.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/models/api_key.rb) agrega `source: "ios_shortcut"`, scope exclusivo `"ios_shortcut"` (validación cruzada `ios_shortcut_scope_matches_source`), expiración por defecto `IOS_SHORTCUT_KEY_LIFETIME = 1.year` y 1 clave activa por usuario por `source`.
- **Resolución y procesamiento de compras:**
  - [app/services/inbound_purchase/card_account_resolver.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/services/inbound_purchase/card_account_resolver.rb): resolución jerárquica por `account_id`, `wallet_card_name` (case-insensitive, con `AmbiguousAccountError`), últimos 4 dígitos (`card_identifier` / `card_last_four`), institución (`institution_name` / `BankCatalog`) y `default_account_id`.
  - [app/services/inbound_purchase/processor.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/services/inbound_purchase/processor.rb): parsing de montos (`Gs. 35.000`, `$12.50`, etc.), conversión FX vía `ExchangeRate`, cascada de categorización en 5 niveles (`L1_explicit`, `L2_normalizer`, `L3_history`, `L4_keywords`, `L5_ai` vía `OpenAI::Client`), creación automática de plan de cuotas si `installments > 1` en tarjeta de crédito, e idempotencia por `external_id`/hash determinístico.
- **Endpoints, seguridad y Settings UI:**
  - [app/controllers/api/v1/base_controller.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/controllers/api/v1/base_controller.rb) (`ensure_ios_shortcut_scope!`) y [app/controllers/api/v1/ios_shortcuts_controller.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/controllers/api/v1/ios_shortcuts_controller.rb) (`GET /api/v1/ios_shortcuts/metadata`, `POST /api/v1/ios_shortcuts/expenses`). Los tokens con scope `"ios_shortcut"` quedan bloqueados con `403 insufficient_scope` en endpoints generales como `/api/v1/accounts`.
  - [app/controllers/settings/ios_shortcuts_controller.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/controllers/settings/ios_shortcuts_controller.rb), vista [app/views/settings/ios_shortcuts/show.html.erb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/views/settings/ios_shortcuts/show.html.erb), Stimulus [app/javascript/controllers/ios_shortcut_guide_controller.js](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/javascript/controllers/ios_shortcut_guide_controller.js), badge Apple Pay en [app/views/transactions/_transaction.html.erb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/views/transactions/_transaction.html.erb) y spec [spec/requests/api/v1/ios_shortcuts_spec.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/spec/requests/api/v1/ios_shortcuts_spec.rb).

### Fase 2B — Modo Personal + Negocio + Consolidado
- **Migración y modelo:** [db/migrate/20261203213000_add_financial_scope_to_accounts.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/db/migrate/20261203213000_add_financial_scope_to_accounts.rb) agrega `accounts.financial_scope` (default `"personal"`, `NOT NULL`) con backfill para `"Mercadería"` y tarjetas `business`.
- **Aislamiento y propagación:**
  - [app/models/account.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/models/account.rb): `FINANCIAL_SCOPES = %w[personal business]`, `scope :for_financial_scope`, `business_scope?`, `personal_scope?`.
  - [app/models/family.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/models/family.rb): `sync_inventory_account!` crea/actualiza `"Mercadería"` con `financial_scope: "business"`.
  - [app/models/current.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/models/current.rb) y [app/controllers/application_controller.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/controllers/application_controller.rb): `Current.active_financial_scope` y `set_financial_scope` en sesión cuando `business_mode_enabled?` está activo.
  - [app/controllers/financial_scopes_controller.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/controllers/financial_scopes_controller.rb) + [app/views/layouts/shared/_financial_scope_switcher.html.erb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/views/layouts/shared/_financial_scope_switcher.html.erb) + aislamiento en [app/models/balance_sheet/account_totals.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/models/balance_sheet/account_totals.rb), [app/models/balance_sheet/net_worth_series_builder.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/models/balance_sheet/net_worth_series_builder.rb), [app/models/income_statement.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/models/income_statement.rb), [app/services/dashboard/summary_builder.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/services/dashboard/summary_builder.rb) y API (`set_api_financial_scope`).

---

## 2. Pruebas Minitest creadas / ampliadas

1. **Fase 1:**
   - [test/models/bank_catalog_test.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/test/models/bank_catalog_test.rb)
   - [test/models/credit_card_py_test.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/test/models/credit_card_py_test.rb)
   - [test/models/credit_card/statement_cycle_calculator_test.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/test/models/credit_card/statement_cycle_calculator_test.rb)
   - [test/models/credit_card/installment_projector_test.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/test/models/credit_card/installment_projector_test.rb)
   - [test/models/credit_card/payoff_simulator_test.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/test/models/credit_card/payoff_simulator_test.rb)
   - [test/controllers/credit_cards_controller_test.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/test/controllers/credit_cards_controller_test.rb) (actualizado aditivamente preservando los tests previos)
   - [test/controllers/credit_card_installment_plans_controller_test.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/test/controllers/credit_card_installment_plans_controller_test.rb)
   - [test/controllers/api/v1/credit_card_installment_plans_controller_test.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/test/controllers/api/v1/credit_card_installment_plans_controller_test.rb)
2. **Fase 2:**
   - [test/models/api_key_ios_shortcut_test.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/test/models/api_key_ios_shortcut_test.rb)
   - [test/services/inbound_purchase/card_account_resolver_test.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/test/services/inbound_purchase/card_account_resolver_test.rb)
   - [test/services/inbound_purchase/processor_test.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/test/services/inbound_purchase/processor_test.rb)
   - [test/controllers/api/v1/ios_shortcuts_controller_test.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/test/controllers/api/v1/ios_shortcuts_controller_test.rb)
   - [test/controllers/settings/ios_shortcuts_controller_test.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/test/controllers/settings/ios_shortcuts_controller_test.rb)
3. **Fase 2B:**
   - [test/models/account_financial_scope_test.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/test/models/account_financial_scope_test.rb)
   - [test/controllers/financial_scopes_controller_test.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/test/controllers/financial_scopes_controller_test.rb)

---

## 3. Verificaciones ejecutadas y resultados observados

| Verificación | Entorno / Comando | Resultado observado |
|---|---|---|
| Sintaxis Ruby 3.4 (`ruby -c`) | Contenedor SSH `financespy-web-1` en `/tmp/v` (solo lectura) | **PASS:** `RUBY 3.4 OK: 54 files` (código app, migraciones, specs rswag y todos los tests nuevos/modificados) |
| Compilación ERB (`ActionView::Template::Handlers::ERB::Erubi` + `RubyVM::InstructionSequence.compile`) | Contenedor SSH `financespy-web-1` en `/tmp/v` (solo lectura) | **PASS:** 16 vistas `.html.erb` nuevas/modificadas compiladas sin errores |
| OpenAPI YAML (`YAML.safe_load`) | Contenedor SSH `financespy-web-1` en `/tmp/v` | **PASS:** `OPENAPI YAML OK: paths=65` |
| Locales YAML (`YAML.safe_load`) | Contenedor SSH `financespy-web-1` en `/tmp/v` | **PASS:** `LOCALES YAML OK: 111 files` |
| JS Stimulus (`node --check`) | Local macOS (`node --check`) | **PASS:** `NODE_CHECK_OK` en `credit_card_wallet_controller.js` e `ios_shortcut_guide_controller.js` |
| `npm run lint` | Local macOS (`biome lint`) | **NO DISPONIBLE:** `sh: biome: command not found` |
| Auditoría rswag (`spec/requests/api/v1/`) | `grep -rn` local | **PASS:** 0 ocurrencias de `expect(` o `assert_*`; todas las operaciones nuevas usan `security [ { apiKeyAuth: [] } ]` |
| Auditoría DDL RLS en migraciones | `grep -rn` en `db/migrate/20261203*` | **PASS:** 0 ocurrencias de `ENABLE ROW LEVEL SECURITY` o `CREATE POLICY`; `db/structure.sql` incluye ambas versiones (`20261203210000`, `20261203213000`) |
| Auditoría Brakeman `:account_id` en `.permit(...)` | `grep -rn` en `app/controllers/` | **PASS en lo nuevo/modificado:** `IosShortcutsController#account_id_param` lee `account_id` fuera de `.permit(...)`; único match previo en repo es `app/controllers/import/uploads_controller.rb:149` |
| Auditoría vistas (`<script>` inline / `bg-primary`) | `grep -rn` en todas las vistas nuevas/modificadas | **PASS:** `CLEAN_VIEWS` (0 coincidencias) |
| Ejecución completa `bin/rails test` | Local macOS / Producción | **NO EJECUTADO:** macOS tiene Ruby 2.6.10 y está prohibido ejecutar tests/migraciones contra la BD de producción (`financespy-web-1`). Se requiere ejecutar `bin/rails test` en CI o entorno Ruby 3.4 con BD de test. |

---

## 4. Hallazgos de auditoría QA

1. **Discrepancia menor de assets SVG en `BankCatalog` vs `app/assets/images/banks/`:**
   - [app/models/bank_catalog.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/models/bank_catalog.rb#L198-L217) define `"mercury"` (`logo_asset: "banks/mercury.svg"`) y `"wise"` (`logo_asset: "banks/wise.svg"`), pero `app/assets/images/banks/` contiene 17 SVGs y no incluye `mercury.svg` ni `wise.svg`.
   - En runtime web no produce error 500 porque [app/views/credit_cards/_wallet_card.html.erb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/views/credit_cards/_wallet_card.html.erb#L5-L7) y [app/views/credit_cards/_form.html.erb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/views/credit_cards/_form.html.erb#L61) restringen `valid_issuers` / `issuer_codes` a los 17 códigos con SVG presente (cayendo a `custom.svg`), pero conviene agregar `mercury.svg` y `wise.svg` o alinear la lista en un PR posterior.
2. **Sincronización inicial al crear `Account` + `CreditCard` nuevo:**
   - En [app/models/credit_card.rb](file:///Volumes/Hitachi%201/01%20-%20Proyectos%20/01%20-%20Finance/Finance-PY/app/models/credit_card.rb#L116), `after_save :sync_account_financial_scope` verifica `account.present?`. Al actualizar una tarjeta existente funciona según lo esperado; al crear una cuenta nueva mediante `Account.create!(accountable: CreditCard.new(usage_label_type: "business"))`, la tarjeta se guarda antes que `Account`, por lo que `account` aún es `nil` en ese callback y el caller debe enviar `account[financial_scope]` explícitamente (como ya hace el formulario web y la API).
