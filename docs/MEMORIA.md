# Memoria Operativa y Arquitectura — Finance-PY (`Mac Desktop / 01 Finance`)

Última actualización: **2026-12-05**

---

## 1. Regla de almacenamiento y entorno local
- **Workspace principal (Mac local):** `/Users/mac/Desktop/01 Finance/01 - Proyectos /01 - Finance/Finance-PY` (respaldo cada 2 días hacia `/Volumes/Hitachi 1/01 - Proyectos ` vía `~/.local/bin/backup-proyectos-hitachi.sh`).
- **Restricción Mac local:** Ruby del sistema es `2.6.10` (`rbenv`/Ruby 3.4 no está en `/usr/bin/ruby`), por lo que `bin/rails test` y `bundle exec` se validan vía Docker/CI/servidor y la sintaxis básica con `ruby -c` o en el contenedor de producción cuando aplica. Node (`node --test`) sí corre directo en Mac.
- **Worktrees para PRs:** `main` está protegido y el workspace principal puede tener cambios locales sin commitear (KMP/docs). Crear siempre un `git worktree` limpio en `/tmp/<rama>` desde `origin/main` para abrir PRs de backend/web. Nunca ejecutar `git pull` destructivo sobre el workspace principal sin revisar el working tree.
- **Reportes obligatorios:** Guardar resúmenes/reportes en `docs/reportes/YYYY-MM-DD-<tema>.md`.

## 2. Producción y Despliegue (`fabrizio@100.105.31.71`)
- **Acceso:** Tailscale `ssh -o BatchMode=yes fabrizio@100.105.31.71` (`~/financespy`).
- **Contenedores Docker:** `financespy-web-1`, `financespy-worker-1`, `financespy-redis-1`, `financespy-postgres-1`, `financespy-caddy-1`.
- **PostgreSQL:** la base y el usuario son `financespy` (variables `$POSTGRES_DB` / `$POSTGRES_USER`, **no** `postgres` ni `financespy_production`). Para consultar o mutar en `rails runner` respetando RLS, configurar `SELECT set_config('app.current_family_id', '<family_id>', false)`.
- **Deploy estándar:** tras mergear PR en GitHub `main`, ejecutar:
  ```zsh
  ssh -o BatchMode=yes fabrizio@100.105.31.71 "cd ~/financespy && bash ./bin/deploy_notebook.sh"
  ```
  *(Espera la imagen GHCR del nuevo SHA hasta 900s, corre migraciones pendientes, recrea `web`/`worker`, reinicia `caddy` y verifica `GET /up -> 200 OK`).*

## 3. Convenciones clave del dominio
- **Logos de Entidades Bancarias:**
  - Web/Rails: `BankCatalog` (`app/models/bank_catalog.rb`) + assets oficiales en `app/assets/images/banks/` (29+ entidades incluyendo `itau_py.svg`, `ueno.svg`, `basa.svg`, `continental.png`, `gnb.png`, `coomecipar.png`, `basa_capital.png`, `takenos.png`). `Account#bank_catalog_entry` hace fallback a `linked_account&.bank_catalog_entry`.
  - Android KMP: `BankLogo.kt` (`BankLogoCatalog` + `BankLogoBadge`) y `shared/src/commonMain/composeResources/drawable/bank_*.png` (`128×128` PNG; los SVGs deben rasterizarse sin márgenes transparentes ni blancos al centro).
- **Ahorro Programado y Saldo Congelado:**
  - `accounts.linked_account_id` relaciona cuentas `Depository` o `Investment` (subtipo `"scheduled_savings"`) con una cuenta bancaria madre (`Depository` no programada de la misma familia).
  - `Account#frozen_balance` suma los ahorros vinculados convertidos a la moneda del banco madre; `Dashboard::AvailableToSpendComponent` excluye `scheduled_savings?`.
  - `BalanceSheet::ClassificationGroup` agrupa subcuentas vinculadas dentro del grupo del banco madre, y las vistas web (`_balance_sheet.html.erb`, `_accountable_group.html.erb`, `/accounts`) + KMP (`BalanceSheetBreakdownCard.kt`) las muestran indentadas justo debajo del banco padre con etiqueta `Subcuenta de <Banco> · Congelado`.
  - En producción (`74e5981a-82b0-4e6c-a15c-47ae80b0cb8a`), `Ahorro Programado` (`c82772a4-333f-4408-95f6-296005aa5d8f`) quedó vinculado a `Banco ITAU` (`35d893ad-8546-4395-94e2-6a71fa8260af`).
- **Conversión FX en Formularios (Transferencias / Transacciones):**
  - El backend (`Transfer::Creator`, `Money#exchange_to`) siempre recibe `exchange_rate` como **multiplicador canónico `origen → destino`**.
  - En el frontend (`app/javascript/utils/fx_conversion.js` + `exchange_rate_form_controller.js` + `_exchange_rate_tabs.html.erb`), si la tasa automática `< 0.05` (p. ej. `PYG → USD`) o la divisa origen es de baja denominación frente a una moneda fuerte, se activa por defecto el modo inverso (`1 USD = ? PYG`), dividiendo `monto_origen / cotización` y escribiendo `1 / cotización` en `exchangeRateField` (`step="any"` para evitar errores HTML5 de validación decimal).

## 4. Android KMP (`native/financespy-kmp`)
- **JDK & SDK requeridos en cada build:**
  ```zsh
  export JAVA_HOME="/Users/mac/Desktop/01 Finance/01 - Proyectos /tools/jdk/jdk-17.0.21.1+2/Contents/Home"
  export ANDROID_HOME="/Users/mac/Desktop/01 Finance/01 - Proyectos /tools/android-sdk"
  export PATH="$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH"
  ```
- **Build & Test:** `./gradlew :shared:testDebugUnitTest :androidApp:testDebugUnitTest :androidApp:assembleDebug --no-daemon`
  - Robolectric `UiVariantVisualCaptureTest` requiere `CompositionLocalProvider(LocalInspectionMode provides true) { PreviewContextConfigurationEffect() }` para cargar drawables de `composeResources` (`painterResource`).
- **Room DB:** actualmente `FinancePyDatabase` está en `version = 8` (`AccountEntity` incluye `institutionDomain`, `linkedAccountId`, `isScheduledSavings`, `frozenBalanceCents`) con `fallbackToDestructiveMigration(dropAllTables = true)`.
- **Dispositivo físico:** Samsung Galaxy `SM-S948B` (serial ADB `R5GL11MGS2H`), paquete `py.com.cdco.financespy` (`versionCode = 5`, `versionName = "0.2.0"`).
