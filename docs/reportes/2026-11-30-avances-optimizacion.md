# Reporte de Avances — Finance-PY

**Fecha:** 2026-11-30  
**Entorno verificado:** `https://finance.cd-co.com.py` (`fabrizio@100.105.31.71`)  
**SHA actual en producción (`main`):** `257dd5ba4e1aa9bce7d8663aaa142860aa133ed6`

---

## 1. Resumen Ejecutivo

Durante este ciclo se implementaron, probaron y desplegaron en producción **3 entregas sucesivas** (PRs `#654`, `#658` y `#659`) orientadas a:
1. Corregir la fecha inicial por defecto al crear cuentas nuevas (hoy en lugar de hace 2 años).
2. Eliminar cuellos de botella de rendimiento en **frío** (cache vacío / arranque del contenedor) y en **caliente** en web, API móvil y vistas principales.
3. Resolver el bloqueo de `429` de Yahoo Finance en `/investments` mediante fallback en lote a CNBC y circuit breaker, además de corregir la consulta SQL de cuentas vinculadas en `/accounts`.

---

## 2. Entregas Realizadas

### A. Fecha de saldo inicial por defecto al día actual — PR `#654` (`065d4170`)
- Al crear una cuenta nueva, el campo de **Fecha de saldo inicial** (`opening_balance_date`) ahora toma `Time.zone.today` por defecto en lugar de `Time.zone.today - 2.years`.

### B. Optimización Integral de Latencia (En Frío y En Caliente) — PR `#658` (`f48a1264`)
- **Infraestructura y autenticación por request:**
  - `app/controllers/concerns/self_hostable.rb`: Reemplazado el `Redis.new.ping` por request (~90 ms de TCP+AUTH+PING en cada petición web y API) por caché en memoria de 30 s + cliente Redis persistente.
  - `app/controllers/concerns/authentication.rb`, `app/controllers/api/v1/base_controller.rb`, `config/initializers/rls_connection_safety.rb`: Throttle de `session_record.touch` (2 min) y `@api_key.update_last_used!` (1 min) para evitar `COMMIT`s en disco en cada `GET`; `Session.eager_load(:user)`; combinación de 2 consultas RLS `:checkout` en 1 `select_one`.
- **Vistas y fragment caching:**
  - Agregado `skip_digest: true` + `Sure.commit_sha` en fragmentos de Dashboard, Sidebar de cuentas y Presupuestos (eliminando errores `Couldn't find template for digesting: Ds/D` y cientos de `Dir.glob`), y memoización de `Sure.version` / `Sure.commit_sha`.
- **Eliminación de N+1 y consultas pesadas:**
  - Inversiones (`InvestmentFlowStatement`, `InvestmentStatement`, `InvestmentStatement::Totals`): reemplazo de 24× N+1 SQL en `unrealized_gains_trend` por consultas agrupadas (`GROUP BY account_id` + `UNION ALL`).
  - `app/models/family.rb`, `app/services/reports/cashflow_projections_builder.rb`, `app/controllers/reports_controller.rb`, `app/controllers/budgets_controller.rb`: combinación de `MAX(entries.updated_at), COUNT(*)` en 1 `pick`; reemplazo de loop de 12 meses por 1 consulta agrupada; prefetch en lote de `ExchangeRate.rates_for`; preload de `{ category: :parent }`.
- **Boot Warmup en frío automático (`config/puma.rb`):**
  - Reparado `on_booted` usando `RlsContext.with_auth_bypass`, sesión efímera limpiada en `ensure`, `X-Forwarded-Proto: https`, seguimiento de `302` y cobertura de las 13 rutas clave (incluyendo `/investments` y `/accounts`).

### C. Fix SQL `/accounts` + Fallback Rápido CNBC en `/investments` — PR `#659` (`257dd5ba`)
- `app/controllers/accounts_controller.rb`: Paréntesis en cada rama `(SELECT 1 FROM ... WHERE family_id = :fid LIMIT 1)` dentro del `UNION ALL` de `family_has_linked_provider_items?`.
- `app/models/provider/yahoo_finance.rb`: Circuit breaker `CHART_RATE_LIMIT_COOLDOWN = 90.seconds` ante `429` en `fetch_chart_with_fallback` y `fetch_news`, más caché negativo corto `NEGATIVE_QUOTE_CACHE_DURATION = 60.seconds` en `fetch_quote_and_series`.
- `app/models/provider/yahoo_finance/fallbacks.rb`: Fallback en lote y barras OHLC diarias vía CNBC (`CNBC_QUOTE_URL`, `CNBC_BARS_BASE_URL`) para índices (`^GSPC`, `^IXIC`, `^DJI`, `^VIX`), futuros (`GC=F`, `CL=F`) y FX (`PYG=X`), restricción de Nasdaq a `us_equity_ticker?`, y `fallback_http_client` con timeout de `3.5s` (`open_timeout: 2s`).
- `app/services/investments/market_tracker_service.rb`: Omisión de llamadas externas para securities `offline?` y reducción de `FETCH_TIMEOUT = 5.seconds` / `DETAILS_TIMEOUT = 2.seconds`.

---

## 3. Métricas Medidas en Producción (`finance.cd-co.com.py`)

| Pantalla / Endpoint | Antes (En Frío) | **Después (En Frío)** | Antes (En Caliente) | **Después (En Caliente)** |
| :--- | ---: | ---: | ---: | ---: |
| **Dashboard** (`GET /`) | `2.361 ms` | **`661 ms`** | `576 ms` *(76 SQL)* | **`59.8 ms`** *(21 SQL)* |
| **Sidebar** (`GET /accounts/sidebar`) | `1.306 ms` | **`102 – 174 ms`** | `916 ms` *(35 SQL)* | **`23.6 ms`** *(14 SQL)* |
| **Transacciones** (`GET /transactions`) | `3.345 ms` | **`513 ms`** | `1.165 ms` | **`249.8 ms`** |
| **Presupuestos** (`GET /budgets/...`) | `3.341 ms` | **`458 ms`** | `912 ms` | **`106.7 ms`** |
| **Reportes** (`GET /reports`) | `3.585 ms` *(168 SQL)* | **`497 ms`** *(105 SQL)* | `851 ms` *(145 SQL)* | **`223.9 ms`** *(81 SQL)* |
| **Inversiones** (`GET /investments`) | `8.668 ms` | **`2.076 – 2.299 ms`** | `8.117 ms` | **`~90 – 760 ms`** |
| **Cuentas** (`GET /accounts`) | `~1.100 ms` | **`204.5 – 285 ms`** | `~420 ms` | **`~180 – 270 ms`** |
| **Boot Warmup Puma** (13 rutas) | *Fallaba* | **`9.265 ms` total** | — | — |
| **Healthcheck HTTPS** (`GET /up`) | — | **`200 OK` (`0.41s`)** | — | — |
