# Auditoría Competitiva: miBilletera (`mibilletera.com.py`) vs. Finance-PY

**Fecha:** 2026-12-03  
**Fuente auditada:** `https://www.mibilletera.com.py` (Changelog hasta `v1.20.0` del 28/11/2026, `/subprocesadores`, `/sitemap.xml`, guía de Apple Pay y bundles públicos `entry-index` / `chunk-Dashboard`).  
**Repositorio comparado:** `/Volumes/Hitachi 1/01 - Proyectos /01 - Finance/Finance-PY`

---

## Resumen Ejecutivo

**miBilletera** evolucionó hacia una PWA (y app iPhone) enfocada 100% en **fricción mínima de captura en Paraguay**, **flujos locales de tarjetas/bancos/intereses**, **canales conversacionales (WhatsApp + MCP OAuth)** y **onboarding sin fricción (modo demo completo + diagnóstico financiero sin registro)**.

Mientras Finance-PY es muy superior en profundidad contable, inversiones/securities, Open Finance internacional, parsers PDF/Upay, ERP/Modo Negocio y apps nativas Android KMP + iOS con widgets y listener de notificaciones Android, **miBilletera posee al menos 11 capacidades concretas que Finance-PY aún no tiene hoy**.

---

## Qué tiene miBilletera que Finance-PY NO posee hoy

### 1. Captura automática en iPhone con Apple Pay + Atajos (iOS Shortcuts)
- **Qué hace miBilletera (`v1.8.0`, `v1.18.0`, `/blog/registrar-gastos-apple-pay-atajos/`):**
  - Token revocable dedicado exclusivamente a Atajos (alcance limitado: solo lee categorías y crea gastos; no ve saldos ni borra nada; dura 1 año).
  - Automatización en **Atajos de iOS** que se dispara sola al pagar con cualquier tarjeta de **Apple Pay**.
  - **Categorización automática en cascada:** 1) reglas del usuario → 2) historial previo del comercio (normalizando variantes como `"BIGGIE EXPRESS 123"` = `"Biggie Express"`) → 3) tipo de comercio → 4) sugerencia por IA (opcional).
  - Marca el gasto con badge `"Apple Pay"`.
- **Estado en Finance-PY:** Tiene `AndroidPurchase::WebhookProcessor` (`POST /api/v1/android_purchases`) + `WalletNotificationListenerService` para **Android**, pero **no tiene integración equivalente para iOS / Apple Pay + Atajos** (iPhone no permite listeners de notificaciones de terceros, por lo que Shortcuts + endpoint dedicado es la vía nativa en iOS).

### 2. Integración bidireccional con WhatsApp (Captura + Recordatorios de Cobro)
- **Qué hace miBilletera (`v1.12.0`, `/subprocesadores`, FAQ):**
  - **Registro de movimientos y avisos vía WhatsApp** (integración con Meta WhatsApp).
  - **Cobros por WhatsApp:** en el módulo de Deudas/Cobros, permite anotar quién te debe, registrar **cobros parciales** y enviar un **recordatorio por WhatsApp con el mensaje ya armado** (incluyendo contacto asociado).
- **Estado en Finance-PY:** Existe `ReceivablesController` (`receivables_controller.rb`) y el job de recordatorios de préstamos (`loan_payment_reminder_job.rb`, push/alarmas Android), pero **no existe integración con WhatsApp** ni generación de recordatorios de cobro listos para enviar por WhatsApp.

### 3. Conexiones IA (MCP) con OAuth, permisos granulares y CRUD completo
- **Qué hace miBilletera (`v1.16.0`, `v1.17.0`, `v1.3.0`):**
  - Conecta **Claude y ChatGPT** mediante MCP con flujo de consentimiento explícito (**OAuth / pantalla "Permitir"**) y permisos granulares por grupo de herramientas: *ver finanzas*, *cargar y editar*, *cambiar ajustes*.
  - **CRUD completo desde el asistente:** crea, edita y borra cuentas, deudas, cobros, tarjetas, transferencias y movimientos (con confirmación obligatoria en escrituras/borrados), actualiza saldos y gestiona etiquetas de uso en tarjetas.
- **Estado en Finance-PY:** `McpController` (`app/controllers/mcp_controller.rb`, `POST /mcp`) ya implementa JSON-RPC 2.0 con `ApiKey` Bearer y scope `read_write`, pero sus 12 herramientas actuales (`app/models/assistant/function/`) son de consulta, análisis de facturas, importación de extractos y recálculo/recordatorio de préstamos: **no expone CRUD de transacciones, cuentas, tarjetas, deudas o transferencias ni flujo OAuth2 de consentimiento por herramienta**.

### 4. Tarjetas de Crédito adaptadas al ciclo real paraguayo + Cuotas + Diseño Billetera
- **Qué hace miBilletera (`v1.1.6`, `v1.1.18`, `v1.2.3`, `v1.4.0`):**
  - **Fechas de cierre y vencimiento** diferenciadas por tarjeta.
  - **Compras en cuotas:** seguimiento de cuotas pagadas vs. pendientes y proyección de compromisos futuros mes a mes.
  - **Etiquetas de uso por tarjeta** (`empresa`, `local` o `persona`) con **historial de quién la usó y desde cuándo**.
  - **Vista "Billetera"** con **24 diseños visuales por emisor** (bancos paraguayos como Itaú, Sudameris, BNF, ueno, Interfisa, BNA, e internacionales como Amex, Bank of America, Chase), barra de línea de crédito vs. gastado y chip opcional.
- **Estado en Finance-PY:** `CreditCard` (`app/models/credit_card.rb`) solo modela `available_credit`, `minimum_payment`, `annual_fee` y `expiration_date`. **No modela ciclo cierre/vencimiento, compras en cuotas proyectadas mes a mes, etiquetas de uso con historial, ni vista visual de tarjetas por emisor**.

### 5. Motor de Interés Compuesto (TNA/TEA) para Cuentas, Fondos Mutuos y CDA (Real vs. Esperado)
- **Qué hace miBilletera (`v1.14.0`, `v1.15.0`):**
  - Permite cargar la **TNA** de una cuenta remunerada, fondo mutuo o **CDA** paraguayo.
  - Calcula **TEA**, proyección del interés del mes y a 12 meses, con **capitalización diaria, mensual o al vencimiento**.
  - Modo **manual** (sugiere el interés) o **automático** (registra el ingreso `"Intereses"` cada período).
  - Botón **«Actualizar saldo»** que guarda la diferencia como rendimiento y compara **Rendimiento Real vs. Esperado** en 1, 3, 6 o 12 meses (excluyendo depósitos y retiros).
- **Estado en Finance-PY:** `Depository` (`app/models/depository.rb`) incluye subtipos `cd` y `money_market`, pero **no calcula TNA/TEA, capitalización periódica, auto-registro de intereses ni comparación de rendimiento real vs. esperado** para instrumentos locales sin ticker bursátil.

### 6. Catálogo visual de Bancos y Entidades Financieras de Paraguay
- **Qué hace miBilletera (`v1.19.0`, `v1.1.15`, `chunk-BancoComboboxImpl`):**
  - Selector unificado de bancos con buscador y **logos oficiales a todo color sin marco blanco** para entidades locales: **Itaú, Sudameris, BNF, ueno, Interfisa, BNA**, además de **Zelle, Uphold, Samsung Pay** y criptos (**BTC, ETH, USDT, USDC, SOL**).
- **Estado en Finance-PY:** Los bancos locales no tienen un catálogo visual unificado con logos vectoriales/a color en los selectores de cuentas/tarjetas/deudas.

### 7. Espacios separados: Personal + Hogar Compartido + Hasta 5 Empresas
- **Qué hace miBilletera (`v1.1.0`, `v1.0.12`):**
  - Switcher de contexto en el menú entre **Personal**, **Hogar compartido** (con permisos de lectura o edición por miembro y trazabilidad de quién cargó cada gasto) y **hasta 5 Empresas activas**.
- **Estado en Finance-PY:** Usa un modelo de `Family` única con `AccountSharing` y un toggle de `BusinessMode` (`RequireBusinessMode`), pero **no permite múltiples espacios de empresa independientes (1..5)** con switcher rápido separado de las finanzas personales/hogar.

### 8. Modo Demo Completo sin Registro (5 años de datos)
- **Qué hace miBilletera (`v1.1.2`, `v1.1.13`, `chunk-demoApi`):**
  - Cualquier visitante entra sin registrarse a una **demo interactiva persistida en `sessionStorage`** con 5 años de evolución patrimonial, tarjetas/bancos de PY/BR/US, Personal + Empresa, gastos de ejemplo de Apple Pay, conversación demo MCP y cobro demo por WhatsApp.
- **Estado en Finance-PY:** Tiene `DemoFamilyRefreshJob` interno, pero **no ofrece un sandbox/demo público sin registro** en la portada para probar toda la app al instante.

### 9. Diagnóstico Financiero Público en 2 Minutos (`/diagnostico`)
- **Qué hace miBilletera (`v1.20.0`, `chunk-FinancialQuiz`):**
  - Cuestionario público de **8 preguntas** (sin registro) sobre gastos, deudas/tarjetas, ahorro y PYG/USD.
  - Entrega un puntaje + 2 o 3 pasos concretos; si el usuario crea cuenta, el Inicio muestra su diagnóstico con atajos directos.
- **Estado en Finance-PY:** No tiene diagnóstico/quiz público de onboarding.

### 10. Importación Asistida con Guía para IA ("Importar desde IA")
- **Qué hace miBilletera (`v1.0.9`, `chunk-AiImportLink`):**
  - Flujo guiado para que el usuario prepare sus datos usando una IA externa (o archivo), con **vista previa antes de importar** y reutilización de cuentas existentes.
- **Estado en Finance-PY:** Tiene importadores CSV/QIF/Mint/Sure/Upay y extractos PDF con LLM, pero no un flujo guiado específico de "preparar datos con tu IA externa + preview".

### 11. UX/Producto Web: Offline PWA real, Atajos de teclado, Changelog in-app y Centro Legal/Blog SEO
- **PWA Offline real (`v1.0.7`):** Funciona sin internet guardando en caché local y sincronizando al reconectar (Finance-PY tiene offline outbox en **Android KMP**, no en la web Rails).
- **Atajos de teclado globales (`v1.1.17`):** `T` Tarjetas, `I` Inicio, `O` Movimientos, `G` Consejos.
- **Aviso de "Nueva versión" in-app + `/changelog` público (`v1.13.0`):** modal animado la primera vez que entra el usuario tras un deploy.
- **Blog SEO local (+70 artículos) + Centro Legal transparente (`/subprocesadores`, `/seguridad/divulgacion`):** contenido educativo adaptado a Paraguay (IPS, IRP, RESIMPLE, CDA, BVA, Informconf, SIPAP).

---

## Dónde Finance-PY ya supera ampliamente a miBilletera (Contexto)

Para priorizar bien el roadmap, vale recordar que **Finance-PY ya tiene ventajas estructurales fuertes** que miBilletera no posee:
1. **Apps Nativas Android (KMP) e iOS (SwiftUI) + Widgets de pantalla de inicio** (4 en Android, 2 en iOS).
2. **Captura automática real en Android** (`WalletNotificationListenerService` leyendo push/SMS bancarios).
3. **Inversiones y Mercado de Valores reales** (holdings, trades, costo base, watchlist, Yahoo Finance / Twelve Data / Tiingo / EODHD / CoinGecko).
4. **Open Finance y Cripto conectados** (Plaid, SimpleFIN, Lunchflow, Enable Banking, SnapTrade, Binance, Coinbase, CoinStats).
5. **Parsers locales avanzados** (extractos PDF bancarios, préstamos Coomecipar instantáneo, liquidaciones Upay).
6. **Modo Negocio ERP completo** (productos/inventario, ventas con foto de factura, órdenes de compra, flota y combustible).
7. **Préstamos con recálculo francés/alemán**, reportes **Sankey**, proyecciones de flujo de caja y normalización de comercios aprendiendo de facturas.

---

## Prioridades Recomendadas para Finance-PY (Quick Wins de Alto Impacto)

1. **Apple Pay + iOS Shortcuts endpoint (`POST /api/v1/ios_shortcuts/expenses`)**: replica exacta de la ventaja #1 de miBilletera reutilizando la lógica de `AndroidPurchase::WebhookProcessor` y `MerchantNormalization`.
2. **Tarjetas de Crédito paraguayas (cierre/vencimiento + compras en cuotas futuras + logos de bancos PY)**: alto impacto diario para el usuario local.
3. **Motor TNA/TEA para CDA y Fondos Mutuos locales** sobre `Depository` (`cd` / `money_market`).
4. **Ampliar `McpController` con herramientas CRUD de escritura** (crear gasto, transferencia, cuenta, deuda) con confirmación.
5. **WhatsApp para registro rápido y recordatorios de `Receivables`**.
