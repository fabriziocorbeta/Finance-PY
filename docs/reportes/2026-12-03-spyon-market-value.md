# Análisis y corrección: SPYON-USD no actualizaba su valor de mercado

**Fecha:** 2026-12-03

## Causa raíz
1. El registro de `SPYON-USD` (`e061aabe-698f-43ae-b9df-85dd7f14ceb1`) en `securities` estaba con `offline = true`, `offline_reason = NULL`, `exchange_operating_mic = NULL` y `0` registros en `security_prices`.
2. `Investments::MarketTrackerService#market_overview` omite peticiones externas cuando `security.offline?` es `true`, cayendo en `fallback_card` (`ACCIÓN`, `current_price = nil`, precio congelado en el costo de compra).
3. `ImportMarketDataJob` (`Security.online`) también excluía `SPYON-USD`, por lo que `holdings` y el widget **Inicio > Panel** (`_investment_summary.html.erb`) mostraban siempre `10,00 $` y `0.0%`.

## Acciones realizadas en producción
- Se actualizó `SPYON-USD` en `securities`: `offline = false`, `offline_reason = NULL`, `exchange_operating_mic = 'CCC'`, `failed_fetch_count = 0`, `failed_fetch_at = NULL`.
- Se importaron 31 precios históricos/actuales con `Security::Price::Importer` (último precio: `740.2224 USD` al `2026-12-03`).
- Se rematerializó el holding con `Balance::Materializer` (resultado: `amount = 9.6814 USD`, `trend = -3.2%`).

## PR preventivo
- PR [#679](https://github.com/fabriziocorbeta/Finance-PY/pull/679) (abierto, pendiente de corregir fallos de CI `Layout/IndentationConsistency` / tests):
  - `Provider::YahooFinance::Fallbacks#coingecko_search_securities`: quitar sufijo `-USD` al consultar CoinGecko.
  - `Security::Resolver#reactivate_if_provider_available!`: reactivar securities con `offline_reason: nil` cuando se indica explícitamente un `price_provider` habilitado.
