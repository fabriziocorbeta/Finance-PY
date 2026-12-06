# Reporte de Implementación: Logos Bancarios Oficiales, Ahorro Programado como Subcuenta y Cotización FX Inversa

**Fecha:** 2026-12-05  
**Producción actual:** `main` @ `5f1711f7cfa438f9442a7d33129ed1614e28208c` (`GET /up` `200 OK`)

---

## 1. Despliegues en Producción (GitHub PRs mergeados y desplegados)

| PR | Commit | Resumen | Verificación |
|---|---|---|---|
| **#685** | `e5a260fd` | Resolución de logos de bancos PY/regionales en **Inicio** (`BankCatalog.match`, `Account#bank_catalog_entry`, `<details open>` en `_balance_sheet.html.erb`, `<datalist>` en `_form.html.erb`). | `deploy_notebook.sh` -> `GET /up` 200 OK |
| **#686** | `6999bd10` | Reemplazo de placeholders por **29 logos oficiales** descargados de los sitios oficiales / App Store en `app/assets/images/banks/` (`itau_py.svg`, `ueno.svg`, `basa.svg`, `continental.png`, `gnb.png`, `coomecipar.png`, `basa_capital.png`, `takenos.png`, etc.). | `deploy_notebook.sh` -> `GET /up` 200 OK |
| **#687** | `2b9d306b` | Vinculación de **Ahorro Programado** a cuenta bancaria madre (`accounts.linked_account_id`, migración `20261205120000_add_linked_account_to_accounts.rb`, subtipo `scheduled_savings` en `Depository` e `Investment`, `frozen_balance`, exclusión en `Dashboard::AvailableToSpendComponent`, API `_account.json.jbuilder` + `spec/swagger_helper.rb`). | `deploy_notebook.sh` -> migración aplicada, `GET /up` 200 OK |
| **#688** | `c508eab9` | Anidado visual como **subcuenta** debajo del banco madre (`BalanceSheet::ClassificationGroup` agrupa subcuentas junto a su `Depository` padre; vistas en `_balance_sheet.html.erb`, barra lateral `_accountable_group.html.erb`, `/accounts` y `_account.html.erb` con etiqueta `Subcuenta de <Banco> · Congelado` y logo heredado). Además se vinculó en producción la cuenta existente `"Ahorro Programado"` (`c82772a4-333f-4408-95f6-296005aa5d8f`) a `"Banco ITAU"` (`35d893ad-8546-4395-94e2-6a71fa8260af`). | `deploy_notebook.sh` -> `GET /up` 200 OK + `rails runner` en prod |
| **#689** | `5f1711f7` | Soporte automático de **cotización FX inversa** para pares de baja denominación (p. ej. `PYG → USD`): nuevo módulo `app/javascript/utils/fx_conversion.js`, actualización de `exchange_rate_form_controller.js` y `_exchange_rate_tabs.html.erb` con selector `⇄ Invertir tasa`, `step="any"` en `_form.html.erb` de transferencias/transacciones y test Node `test/javascript/fx_conversion_test.mjs`. | `node --test test/javascript/fx_conversion_test.mjs` (5/5 OK), CI `lint` + `lint_js` + `scan_js` OK, `deploy_notebook.sh` -> `GET /up` 200 OK |

---

## 2. Detalle técnico clave

### A. Logos oficiales y subcuentas de Ahorro Programado (Web + API)
- **Catálogo (`app/models/bank_catalog.rb`):** `Account#bank_catalog_entry` busca coincidencia directa por `issuer_code`, `institution_domain`, `institution_name` o `name`, y si no hay match directo hereda `linked_account&.bank_catalog_entry` (permitiendo que un ahorro programado tome el logo del banco madre, ej. `banks/itau_py.svg`).
- **Agrupación en Balance Sheet (`app/models/balance_sheet/classification_group.rb`):** las cuentas con `linked_account_id` cuyo banco madre está en el mismo grupo se ubican bajo el `accountable_type` del banco padre (`Depository` / `Efectivo`) en lugar de quedar aisladas en `Inversión`.
- **Disponible vs. Congelado:** `Dashboard::AvailableToSpendComponent` excluye `.reject(&:scheduled_savings?)` para no sumar dinero congelado como efectivo disponible.
- **Dato en producción ajustado:** En `financespy-postgres-1`, `Ahorro Programado` (`c82772a4-333f-4408-95f6-296005aa5d8f`) tenía `linked_account_id = NULL` y `investments.subtype = 'other'`. Se actualizó a `subtype = 'scheduled_savings'`, `linked_account_id = '35d893ad-8546-4395-94e2-6a71fa8260af'` (`Banco ITAU`), `institution_name = 'Itaú Paraguay'` y se limpió `Rails.cache`.

### B. Cotización FX inversa (`PYG → USD`)
- **Causa raíz:** Para `PYG → USD`, `ExchangeRateLookup` devolvía la tasa canónica multiplicativa (`0.000156272713`), pero el usuario en Paraguay ingresa la cotización de mercado habitual (`6393.41`, i.e., `1 USD = 6393.41 PYG`). Al escribir `6393.41`, el formulario multiplicaba `380000 × 6393.41 = 2429495800.00 USD` en lugar de dividir.
- **Solución (`fx_conversion.js` + `exchange_rate_form_controller.js` + `_exchange_rate_tabs.html.erb`):**
  - Cuando `fetchedRate < 0.05` (o `fromCurrency` está en `LOW_UNIT_CURRENCIES` hacia una divisa fuerte cuando no hay tasa automática), se activa el modo inverso (`1 USD = ? PYG (divide)`), precargando `formatInverseQuote(rate)` (ej. `6399.07`).
  - Al editar el campo visible (`inverseRateField`), se calcula `destAmount = amount / quote` (`380000 ÷ 6393.41 = 59.44 USD`) y se escribe en `exchangeRateField` el multiplicador canónico (`1 / quote`) que espera `Transfer::Creator` / `Money#exchange_to`.
  - Incluye botón manual `⇄ Invertir tasa` y vista legible en **Calcular tasa** (`1 USD = 6393.00 PYG`).

---

## 3. App Nativa Android KMP (`native/financespy-kmp`)

- **Drawables oficiales:** 31 logos rasterizados a `128×128` PNG en `shared/src/commonMain/composeResources/drawable/bank_*.png` (`itau_py`, `ueno`, `basa`, `rio`, `vision` y `mercury` convertidos limpiamente desde SVG sin márgenes blancos).
- **Resolución y UI:**
  - `BankLogo.kt` (`BankLogoCatalog` + `BankLogoBadge`): espejo de `BankCatalog.rb` con prioridad de alias largos (`"basa capital"` antes que `"basa"`) y herencia desde `linkedAccountId`.
  - `AccountDto.kt`, `AccountEntity.kt`, `FinancePyDatabase.kt` (subido a `version = 8`), `SyncEngine.kt`, `AccountDetailViewModel.kt`, `AccountFormViewModel.kt`, `DashboardViewModel.kt`: soporte completo offline/online para `institution_domain`, `linked_account_id`, `is_scheduled_savings` y `frozen_balance_cents`.
  - `BalanceSheetBreakdownCard.kt` (Android + iOS): grupos expandidos por defecto, logos bancarios, totales congelados y subcuentas indentadas debajo de su banco madre (`Subcuenta de <Banco> · Congelado`).
  - `AccountFormScreen.kt` + `AccountDetailScreen.kt` + `DebtsListScreen.kt`: subtipo `Ahorro Programado` + selector de cuenta bancaria vinculada y desglose `Disponible / Congelado / Total en entidad` navegable.
- **Pruebas y compilación (`./gradlew :shared:testDebugUnitTest :androidApp:testDebugUnitTest :androidApp:assembleDebug --no-daemon`):**
  - `:shared:testDebugUnitTest`: **127 tests**, `0` fallos, `3` saltados preexistentes (incluye `BankLogoCatalogTest` `2/2` y `UiVariantVisualCaptureTest` ajustado con `PreviewContextConfigurationEffect()`).
  - `:androidApp:testDebugUnitTest`: **29 tests**, `0` fallos.
  - APK generado (`32M`): `native/financespy-kmp/androidApp/build/outputs/apk/debug/androidApp-debug.apk`.
  - *Nota ADB:* la primera compilación del día (`v0.2.0`, `versionCode 5`) se instaló por USB en `R5GL11MGS2H` (`SM_S948B`); la recompilación posterior con subcuentas anidadas espera reconexión USB del teléfono.

---

## 4. Observaciones en CI
- En GitHub Actions de los PRs `#687`–`#689`, `ci / lint` (RuboCop), `ci / lint_js` (Biome) y `ci / scan_js` pasaron en verde; `ci / test` falla de forma preexistente en `bin/rails db:seed` por 5 migraciones pendientes entre las últimas migraciones y `db/schema.rb` (`20261124000000`–`20261205120000`), y `ci / scan_ruby` reporta alertas preexistentes de Brakeman. Queda registrado en `docs/PENDING.md`.
