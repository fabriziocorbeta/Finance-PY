---
name: android-widgets-dev
description: >-
  Guía y runbook para crear, modificar, compilar e instalar widgets nativos de
  pantalla de inicio (Android KMP e iOS WidgetKit) y mantener el Design System
  Matte Dark Mode Fintech en Finance-PY.
---

# Mobile Home Screen Widgets, Deep Links & Design System (Finance-PY)

## 1. Entorno local y compilación / instalación rápida (macOS)
Las herramientas locales viven en `/Users/mac/Desktop/01 Finance/01 - Proyectos /tools/`:

```bash
export JAVA_HOME=$(ls -d "/Users/mac/Desktop/01 Finance/01 - Proyectos /tools/jdk"/*/Contents/Home | head -n 1)
export ANDROID_HOME="/Users/mac/Desktop/01 Finance/01 - Proyectos /tools/android-sdk"
export PATH="$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$PATH"

adb devices
cd "native/financespy-kmp" && ./gradlew :androidApp:installDebug
```

- **Reinstalación rápida si el dispositivo se desconecta durante Gradle:** Si `:androidApp:packageDebug` ya generó la APK, no recompilar todo; ejecutar directamente:
  ```bash
  "$ANDROID_HOME/platform-tools/adb" install -r "native/financespy-kmp/androidApp/build/outputs/apk/debug/androidApp-debug.apk"
  ```
- **Daemon de Gradle colgado:** Si Gradle o `KotlinCompileDaemon` quedan consumiendo CPU sin avanzar en el log, detenerlos con `pkill -9 -f 'GradleDaemon|KotlinCompileDaemon'` antes de relanzar `./gradlew`.

## 2. Design System Lock: Matte Dark Mode Fintech
Aplicar siempre esta paleta y geometría tanto en widgets (Android e iOS) como en el modo oscuro de la app KMP (`Color.kt`, `Theme.kt`, `Type.kt`):
- **Fondos y Superficies:** `ObsidianBg` `#0E1116`, `CardSurface` `#181D26`, `ElevatedSurface` `#1F2633`, borde `1dp` `#262E3D`.
- **Acentos Semánticos:** Esmeralda `#10B981` (disponible/ingresos/ganancias), Ámbar `#F59E0B` (alerta >75%), Coral `#EF4444` (gastos/pasivos/pérdidas), Cian `#38BDF8` (ventas/ERP).
- **Texto y Tipografía Tabular (`tnum`):** Texto primario `#F9FAFB`, secundario `#9CA3AF`, atenuado `#6B7280`. Obligatorio `android:fontFeatureSettings="tnum"` en XML Android, `fontFeatureSettings = "tnum"` en Compose `Typography` y `.monospacedDigit()` en SwiftUI/WidgetKit.
- **Geometría:** Radio `20dp` en tarjetas principales y widgets, `14dp` en sub-tarjetas y botones, `6dp` en píldoras de porcentaje.

## 3. Reglas obligatorias para Widgets Android & iOS
1. **Datos y Kotlin 2.1:** Leer el JSON cifrado de `AndroidDashboardCache` y `AndroidOfflineStore` (`cache_market_tracker`, `cache_current_budget`, `cache_recent_transactions`) usando `org.json.JSONObject`/`JSONArray`. **Nunca** usar `continue` o `break` dentro de lambdas inline como `.ifBlank { continue }` (falla en Kotlin 2.1); usar `if (str.isEmpty()) continue`.
2. **Gráficos en `RemoteViews` (Android):** Para anillos circulares degradados o íconos vectoriales por categoría en widgets nativos, renderizar `Bitmap` con `android.graphics.Canvas` + `LinearGradient` y asignarlo con `views.setImageViewBitmap(...)`.
3. **Dinero líquido disponible:** Sumar únicamente cuentas líquidas (`depository`, `cash`, `checking`, `savings`) bajo `classification == "asset"`. **Nunca** hacer fallback a `net_worth`.
3. **Redimensionado libre (One UI / Android):**
   - En `res/xml/widget_*_info.xml`: `minWidth="40dp"`, `minHeight="40dp"`, `minResizeWidth="40dp"`, `minResizeHeight="40dp"`, `targetCellWidth="2"`, `targetCellHeight="2"`, `resizeMode="horizontal|vertical"`, sin `maxResizeWidth`/`maxResizeHeight`.
   - Sobrescribir `onAppWidgetOptionsChanged` para alternar entre layout compacto (`2×2`) y extendido (`minWidthDp >= 220`).
4. **Auto-actualización y Deep Links (`financespy://widgets/<destino>`):**
   - Registrar todo provider en `AndroidManifest.xml` y en `WidgetUpdater.updateAll(context)` (`BalanceWidgetProvider`, `ExpensesWidgetProvider`, `MarketWidgetProvider`, `PortfolioWidgetProvider`).
   - Configurar cada widget con su deep link (`financespy://widgets/available`, `financespy://widgets/recent_expenses`, `financespy://widgets/investments`, `financespy://widgets/budgets`, `financespy://widgets/sales`) respetando el bloqueo biométrico antes de navegar.

Referencia completa: `docs/widgets-implementation.md`.
