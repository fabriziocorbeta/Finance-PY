# Análisis e Implementación: Carga Rápida de Gastos con Foto de Factura y Texto IA

**Fecha:** 2026-12-07  
**Referencia analizada:** Capturas móviles de *Lukas / GarAI* — carga multimodal (foto de recibo y texto en lote con IA).  
**Repositorio:** `/Users/mac/Desktop/01 Finance/01 - Proyectos /01 - Finance/Finance-PY`

---

## 1. Hallazgos del Análisis Competitivo

1. **Descubribilidad inmediata (Botón flotante `+` y accesos de 1 toque):**
   En lugar de exigir navegar hasta un formulario largo y escribir todos los campos antes de adjuntar el comprobante, la acción principal arranca con la cámara o con texto natural en lote (*"Almuerzo 25 mil + Uber 12k"*).
2. **Jerarquía "IA primero, formulario manual como respaldo":**
   La IA extrae comercio, fecha, monto y categoría y presenta tarjetas compactas listas para guardar con un toque, dejando *"Editar detalles"* / *"Prefiero registrarlo manualmente"* como vía secundaria.
3. **Brecha detectada en Finance-PY antes de este cambio:**
   Finance-PY ya poseía `Provider::Openai::InvoiceAnalyzer` (RUC, Razón Social, N° de factura SET/SIFEN, montos PYG/USD e ítems/litros), `MerchantNormalization::InvoiceLearner` y captura de cámara con rotación EXIF en `MainActivity.kt`, pero `TransactionFormScreen.kt` solo permitía subir la foto **después** de rellenar y guardar el gasto manualmente.

---

## 2. Implementación Realizada

### A. Backend Rails API v1
- **Rutas (`config/routes.rb`):**
  - `POST /api/v1/transactions/analyze_invoice` (`multipart/form-data`, `JPEG/PNG/GIF/WEBP/PDF` hasta 10 MB).
  - `POST /api/v1/transactions/parse_text` (`application/json`, texto libre o múltiples líneas pegadas).
- **Extractor de texto libre (`app/models/provider/openai/text_transactions_extractor.rb` + `Provider::Openai#extract_text_transactions`):**
  - Convierte expresiones coloquiales paraguayas (`"25 mil"`, `"12k"`, `"1,5 millones"`, `"185.000"` en `PYG`, o decimales en `USD`) y divide entradas combinadas en movimientos individuales con protección `UntrustedDataFormatting`.
- **Sugeridor contextual (`app/services/ai_transaction_suggester.rb`):**
  - Vincula automáticamente `Merchant` existente por **RUC (`tax_id`)** o nombre normalizado.
  - Sugiere **Categoría** en cascada: nombre explícito → `TransactionNormalizer` (`MerchantAlias`) → historial del comercio en la familia → keywords locales de Paraguay (`InboundPurchase::Processor::LOCAL_PY_KEYWORD_GROUPS` + combustible).
  - Sugiere **Cuenta transaccional** escribible (excluyendo `scheduled_savings`, priorizando efectivo si `payment_method == "cash"` o cuenta habitual en la misma moneda).
  - Pre-arma `suggested_fuel_log` (vehículo, tipo de combustible, marca, litros y costo) cuando la factura contiene ítems de combustible y la familia posee `FleetVehicle`.
- **Controlador (`app/controllers/api/v1/transactions_controller.rb`):**
  - Acciones `analyze_invoice` y `parse_text` protegidas con `ensure_write_scope` y control de cuota `UsageQuota.llm_quota_exceeded?`.
- **Tests y Documentación OpenAPI:**
  - Minitest: `test/controllers/api/v1/transactions_controller_test.rb` y `test/models/provider/openai/text_transactions_extractor_test.rb`.
  - OpenAPI / `rswag`: `spec/swagger_helper.rb`, `spec/requests/api/v1/transactions_spec.rb` (docs-only con `X-Api-Key`) y `docs/api/openapi.yaml`.

### B. App Móvil Android KMP (`native/financespy-kmp`)
- **DTOs y Cliente API:**
  - `shared/src/commonMain/kotlin/py/com/cdco/financespy/api/dto/QuickCaptureDto.kt`
  - `FinancePyApi#analyzeInvoicePhoto` y `FinancePyApi#parseTransactionsText` (+ soporte en `DemoFinancePyApi.kt`).
- **Botón Flotante `+` Global y Hoja Rápida de 1 Toque:**
  - `QuickCaptureFloatingMenu` y `QuickCaptureBottomSheet` (`shared/src/commonMain/kotlin/py/com/cdco/financespy/screens/components/QuickCaptureFabAndSheet.kt`).
  - `QuickCaptureViewModel` (`shared/src/commonMain/kotlin/py/com/cdco/financespy/screens/QuickCaptureViewModel.kt`).
  - Integrado en `App.kt` sobre las pantallas principales (`Inicio`, `Presupuestos`, `Transacciones`, `Deudas`, `Reportes`), desplegando:
    1. **📷 Toma foto del recibo** → cámara → análisis IA → tarjeta resumen 1-toque (*Guardar gasto* + subida automática de foto adjunta, o *Editar detalles* que pre-rellena `TransactionFormScreen`).
    2. **📄 Subir factura o PDF** → selector de imagen/PDF → hoja rápida de 1 toque.
    3. **✨ Escribe varios con IA** → entrada tipo *"Almuerzo 25 mil + Uber 12k"* → tarjetas coloreadas por categoría → *Guardar N movimientos*.
    4. **✏️ Registrar manualmente** → `TransactionFormScreen` (que ahora también incluye botón *"Autocompletar campos desde esta factura con IA"*).
  - Soporte de cola local `OfflineOutbox` si se pierde conectividad al guardar.
- **Widget de Pantalla de Inicio y App Shortcuts:**
  - Botón `+ Factura` en `widget_expenses.xml` y `widget_expenses_wide.xml` (`ExpensesWidgetProvider.kt`) apuntando a `financespy://widgets/scan_invoice`.
  - App Shortcuts estáticos al mantener presionado el ícono (`androidApp/src/main/res/xml/shortcuts.xml` + `AndroidManifest.xml`): *"Escanear factura"* y *"Gasto rápido IA"*.
  - Manejo de deep links `scan_invoice` y `quick_text` en `MainActivity.kt`.
- **Tests Unitarios KMP:**
  - `shared/src/commonTest/kotlin/py/com/cdco/financespy/screens/QuickCaptureViewModelTest.kt`.
