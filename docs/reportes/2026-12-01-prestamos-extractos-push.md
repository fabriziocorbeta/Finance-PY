# Reporte de Avances — Recálculo de Préstamos, Extractos, Recordatorios Push y Agente IA

**Fecha:** 2026-12-01  
**Entorno verificado:** `https://finance.cd-co.com.py` (`fabrizio@100.105.31.71`) y celular `R5GL11MGS2H` (`py.com.cdco.financespy.dev`)  
**SHA actual en producción (`main`):** `45f7e82c12796fd0bc39e63b5be24f1a54b414e4`

---

## 1. Resumen Ejecutivo

Se implementó, verificó y desplegó en producción y en la APK Android el flujo completo de gestión de préstamos basado en extractos de pagos:
1. **Recálculo automático de préstamos** (sistema francés y alemán) a partir de los pagos registrados o importados desde extractos PDF.
2. **Parser instantáneo para extractos de Coomecipar** (< 1 s) + corrección del cliente LLM (`OpenAI::Client` / NVIDIA NIM) + barra de progreso con conteo regresivo vía Stimulus.
3. **Unificación de pagos por fecha** con desglose visible de **Capital • Interés • Total** en Activity y en Overview.
4. **Recordatorios de pago por notificación push** tanto en Web/PWA (VAPID + `aes128gcm` en Ruby puro + Sidekiq Cron diario) como en la APK Android (`AlarmManager` + `/api/v1/loans/reminders`).
5. **Herramientas del Agente de IA** para consultar detalles recalculados, recalcular préstamos y configurar recordatorios desde el chat.

---

## 2. Entregas Realizadas y Desplegadas

### A. Motor de Recálculo de Préstamos y Extractos — PR `#661` (`310b19cc`) & `#662` (`4ead9909`)
- `app/models/loan/recalculator.rb`, `app/models/loan.rb`: cálculo de capital amortizado, interés pagado, saldo restante, cuota recalculada (francés y alemán), meses restantes proyectados, progreso porcentual, fecha estimada de cancelación e historial de pagos.
- `app/services/statement_parser/`: soporte de extractos de préstamos (`principal_cents`, `interest_cents`, `due_date`, `statement_type: "loan_payment"`), registro negativo en cuentas `Loan` con `kind: "loan_payment"` y recálculo automático al confirmar.
- `app/controllers/loans_controller.rb`: acciones `POST /loans/:id/recalculate` y `POST /loans/:id/test_reminder`.
- `app/views/statement_imports/show.html.erb`: selector de cuenta destino (incluyendo cuentas de préstamo) y entidad `Coomecipar`.

### B. Recordatorios Push (Web/PWA + APK Android) — PR `#661` / `#662`
- Migración `20261130000000_add_push_reminders_to_loans_and_create_push_subscriptions.rb`: columnas `payment_due_day`, `reminder_days_before`, `reminder_enabled`, `last_reminder_sent_on` en `loans` y tabla `push_subscriptions`.
- `app/services/web_push_sender.rb`, `app/models/setting.rb`: envío Web Push RFC 8291/8292 en Ruby puro (`OpenSSL` + `jwt`) con generación automática de claves VAPID.
- `app/jobs/loan_payment_reminder_job.rb`, `config/schedule.yml`: cron diario `loan_payment_reminders` (`0 12 * * *` UTC / 09:00 PY).
- `app/views/pwa/service-worker.js` (`v7`), `app/javascript/controllers/push_notifications_controller.js`, `app/controllers/push_subscriptions_controller.rb`.
- Android (`native/financespy-kmp`): `LoanReminderNotifier.kt`, `LoanReminderReceiver.kt`, `POST_NOTIFICATIONS` en `AndroidManifest.xml`, `GET /api/v1/loans/reminders` + OpenAPI (`spec/requests/api/v1/loan_reminders_spec.rb`).

### C. Accesos UI, Agente de IA y Botón en APK — PR `#663` (`b9ed5241`) & `#664` (`ecabc3fb`)
- Botones **Importar extracto de pagos** y **Recalcular préstamo** añadidos en el menú **`+ Nuevo`** de Activity (`app/components/UI/account/activity_feed.html.erb`) y en **`...`** (`app/views/accounts/show/_menu.html.erb`), además de la pestaña **Overview**.
- Agente de IA (`app/models/assistant.rb`): nuevas funciones `get_loan_details`, `recalculate_loan`, `configure_loan_reminder` y soporte de cuentas `Loan` en `import_bank_statement`.
- APK Android (`AccountDetailScreen.kt`, `DebtsListScreen.kt`, `App.kt`): detección case-insensitive (`equals("Loan", ignoreCase = true)`) y botón **Importar extracto de pagos (PDF)** en detalle del préstamo.

### D. Parser Instantáneo Coomecipar, Barra Stimulus y Unificación de Pagos — PR `#665` (`e4b41a46`), `#666` (`34432164`), `#667` (`45f7e82c`)
- `app/services/statement_parser/coomecipar_loan_parser.rb`: parser determinístico (< 50 ms) que agrupa cuotas por `Fecha Pago` y suma capital e interés.
- `app/services/statement_parser/claude_parser.rb` & `app/jobs/statement_parse_job.rb`: reemplazo de `Anthropic::Client` (inexistente) por `OpenAI::Client` usando la configuración NVIDIA NIM de producción y captura de `StandardError`.
- `app/javascript/controllers/statement_progress_controller.js`: barra de progreso azul (`#2563eb`) y conteo regresivo compatible con Turbo Drive.
- `app/views/transactions/_transaction.html.erb` & `app/views/loans/tabs/_overview.html.erb`: desglose **Capital • Interés • Total** en Activity y columna **Total pagado** en Overview.
- **Reconciliación en producción (`Coomecipar `):** eliminado el duplicado manual de `Gs. 650.000` (`14/11/2026`) y unificados los pagos por fecha → saldo exacto **`Gs. 8.224.238`** (`Gs. 1.775.762` amortizados + `Gs. 138.616` de interés).

---

## 3. Pendientes
Ver [docs/PENDING.md](../PENDING.md) (quedan únicamente: dejar un solo `NotificationListenerService` activo en Android y, opcionalmente, registrar la contrapartida saliente de `Gs. 223.273` en `Banco ITAU`).
