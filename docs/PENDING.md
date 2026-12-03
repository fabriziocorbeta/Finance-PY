# Pendientes de Implementación y Operación (Finance-PY)

Lista de tareas pendientes para retomar en próximas sesiones o despliegues.

## Móvil (Android)

- [x] **Instalar la APK debug actualizada en el celular (`SM-S948B`)** — Instalada en `R5GL11MGS2H` el `2026-12-01` (incluye además recordatorios nativos de préstamos y botón *Importar extracto de pagos (PDF)* en `AccountDetailScreen`).

- [ ] **Dejar un solo Notification Listener habilitado en Android**
  - Actualmente están activos tanto `py.com.cdco.financespy` como `py.com.cdco.financespy.dev`. Desactivar el que no se use activamente en *Ajustes → Acceso a notificaciones* para evitar lecturas/capturas duplicadas.

## Datos / Reconciliación (30/11/2026)

- [ ] **Contrapartida saliente de `Gs. 223.273` en `Banco ITAU`**
  - El ingreso de `Gs. 223.273` en `Coomecipar LTDA` (`Transferencia ITAU S.A.`) ya fue registrado, pero Itaú no envía notificación push/SMS al emitir transferencias SIPAP. Si se desea reflejar el movimiento completo, registrar la salida en `Banco ITAU` por `Gs. 223.273` con fecha `2026-11-30` (al ejecutar `auto_match_transfers!` se vinculará como `Transfer`).

- [x] **Desglose del débito Serviweb de `Gs. 660.000` en `Coomecipar LTDA`** — Resuelto mediante la importación del extracto de Coomecipar: `Gs. 624.001` de amortización de capital + `Gs. 35.999` de interés (`30/11/2026`), unificado en el préstamo `Coomecipar` (saldo exacto `Gs. 8.224.238`).
