# Plan Técnico Profundo: Apple Pay (iOS), WhatsApp Bidireccional y Tarjetas de Crédito PY

**Fecha:** 2026-12-03  
**Referencia:** Auditoría `docs/reportes/2026-12-03-auditoria-mibilletera-vs-finance-py.md`  
**Alcance:** Ítems 1 (Apple Pay + iOS Shortcuts), 2 (WhatsApp Bidireccional) y 4 (Tarjetas de Crédito PY)

---

## 1. Arquitectura Transversal: `InboundPurchase::Processor`

Extraer la lógica probada de `app/models/android_purchase/webhook_processor.rb` a un motor compartido `InboundPurchase::Processor` que sirva a **Android Wallet Listener**, **iOS Apple Pay / Shortcuts** y **WhatsApp Bot**:

- **Resolución inteligente de cuenta:** `account_id` → `wallet_card_name` (Apple Pay) → `last_four`/alias (WhatsApp) → cuenta default de la familia.
- **Categorización en cascada (5 niveles):** 1) Categoría explícita → 2) `TransactionNormalizer` + `FamilyMerchant`/`MerchantAlias` → 3) Motor de `Rule` → 4) Keywords locales PY → 5) Fallback LLM (`OpenAI::Client`) opt-in.
- **Idempotencia y conciliación:** `external_id` + ventana `+/-1 día` con `account.with_lock`, `auto_match_family_transfers`, `sync_affected_accounts` y soporte multi-moneda (`PYG`, `USD`, `BRL`, `EUR`).

---

## 2. Fases de Ejecución

### Fase 1 — Ítem 4: Tarjetas de Crédito Adaptadas a Paraguay
- **Fix crítico de esquema:** ampliar `credit_cards.available_credit`, `minimum_payment` y `annual_fee` de `numeric(10,2)` a `numeric(19,4)` para evitar overflow en Guaraníes.
- **Nuevos campos en `credit_cards`:** `credit_limit`, `closing_day`, `due_day`, `issuer_code`, `card_network`, `card_theme`, `last_four`, `wallet_card_name`, `usage_label`, `usage_label_type`, `show_chip`.
- **Nuevas tablas (sin DDL de RLS en migración Rails; script RLS aparte en `docs/sql/`):**
  - `credit_card_installment_plans` (compras en cuotas con proyección mensual).
  - `credit_card_usage_histories` (historial auditable de etiquetas de uso).
- **Servicios:**
  - `CreditCard::StatementCycleCalculator` (ciclo abierto, resumen cerrado, días al cierre, indicador *"Mejor día para comprar"*, subtotales multi-moneda Gs. + USD).
  - `CreditCard::InstallmentProjector` (*Muro de Cuotas* a 6/12 meses integrado en `Reports::CashflowProjectionsBuilder`).
  - `CreditCard::PayoffSimulator` (ahorro en intereses Pago Total vs. Pago Mínimo).
  - `BankCatalog` + SVGs vectoriales propios de bancos paraguayos (`app/assets/images/banks/`).
- **UI + API:** Vista Billetera `/credit_cards`, pago rápido de resumen, controladores Stimulus sin `<script>` inline, API v1 + OpenAPI (`rswag`).

### Fase 2 — Ítem 1: Apple Pay + Atajos de iPhone (iOS Shortcuts)
- **Token dedicado en `ApiKey`:** `source: "ios_shortcut"`, `scopes: ["ios_shortcut"]`, expiración 1 año, revocable; rechazado con `403` fuera de `Api::V1::IosShortcutsController`.
- **Endpoints API v1:**
  - `GET /api/v1/ios_shortcuts/metadata` (categorías + cuentas con `wallet_card_name`).
  - `POST /api/v1/ios_shortcuts/expenses` (parsing flexible de montos/monedas, match automático por tarjeta de Apple Wallet, soporte opcional de cuotas, geolocalización, badge `"Apple Pay"`, respuesta con resumen y cupo restante para notificación nativa iOS).
- **UI Ajustes:** `Settings::IosShortcutsController` con generación/revocación de clave, mapeo de tarjetas Wallet, dos plantillas de atajo (*Silencioso* e *Interactivo*) y simulador de pago en vivo.

### Fase 3 — Ítem 2: WhatsApp Bidireccional (Cobros + Bot Multimodal)
- **Capa A (sin dependencias externas):**
  - Extender `receivables` con `contact_name`, `contact_phone`, `reminder_template`, `last_reminded_at`, `reminder_count`.
  - `Receivable::WhatsappReminderBuilder` usando `installment_schedule` + plantillas PY + enlace `https://wa.me/...` + cobro parcial rápido (Web + API v1 para Android/iOS).
- **Capa B (Meta WhatsApp Cloud API):**
  - Tablas `whatsapp_links` (vinculación OTP 6 dígitos + preferencias de alertas) y `whatsapp_messages` (auditoría + idempotencia por `wamid`).
  - Webhook `Api::V1::Webhooks::WhatsappController` con verificación HMAC `X-Hub-Signature-256` y procesamiento asíncrono en `Whatsapp::InboundMessageJob`.
  - `Whatsapp::MessageRouter` multimodal: **Texto natural** (gastos/cuotas/consultas vía `Assistant::Function`), **Foto de factura/comprobante** (vía `ReceiptExtractor` + `TransactionAttachment`) y **Audio de voz** (transcripción Whisper vía `OpenAI::Client`), con botones interactivos `[✅ Correcto] [✏️ Categoría] [🗑️ Deshacer]`.
  - `Whatsapp::AlertsJob` (Sidekiq Cron): vencimientos de tarjeta, cuotas de préstamo/cobro y umbrales de presupuesto.

---

## 3. Verificación por Fase
- `bin/rails test` (unitarios + integración API/seguridad).
- `RAILS_ENV=test bundle exec rake rswag:specs:swaggerize` (rswag docs-only).
- `bin/rubocop`, `npm run lint` (Biome) y `bin/brakeman`.
- Script SQL de políticas RLS para producción en `docs/sql/`.
