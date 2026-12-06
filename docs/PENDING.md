# Pendientes de Implementación y Operación (Finance-PY)

Lista de tareas pendientes para retomar en próximas sesiones o despliegues.

## Móvil (Android)

- [x] **Instalar APK con logos bancarios oficiales y Ahorro Programado (`SM-S948B`)** — Primera compilación `v0.2.0` (`versionCode 5`) instalada en `R5GL11MGS2H` el `2026-12-05`.
- [x] **Reinstalar la última compilación del APK con subcuentas anidadas en `SM-S948B` (`R5GL11MGS2H`)** — Reinstalada vía USB el `2026-12-06` (`py.com.cdco.financespy.dev`, `versionCode 5`, `v0.2.0`).
- [ ] **Dejar un solo Notification Listener habilitado en Android**
  - Actualmente están activos tanto `py.com.cdco.financespy` como `py.com.cdco.financespy.dev`. Desactivar el que no se use activamente en *Ajustes → Acceso a notificaciones* para evitar lecturas/capturas duplicadas.

## CI / Base de Datos

- [ ] **Sincronizar `db/schema.rb` con las 5 migraciones recientes**
  - Actualmente `ci / test` falla en `bin/rails db:seed` por 5 migraciones no volcadas en `db/schema.rb` (`20261124000000`, `20261124010000`, `20261130000000`, `20261201000000`, `20261205120000`). Ejecutar `rails db:migrate` en entorno de desarrollo con PostgreSQL para actualizar `db/schema.rb` en un PR limpio.
- [x] **Limpiar workspace local KMP** — Cambios locales de Android KMP (`native/financespy-kmp/`), skills y docs integrados vía PR a `main` el `2026-12-06`.

## Datos / Reconciliación (30/11/2026)

- [ ] **Contrapartida saliente de `Gs. 223.273` en `Banco ITAU`**
  - El ingreso de `Gs. 223.273` en `Coomecipar LTDA` (`Transferencia ITAU S.A.`) ya fue registrado, pero Itaú no envía notificación push/SMS al emitir transferencias SIPAP. Si se desea reflejar el movimiento completo, registrar la salida en `Banco ITAU` por `Gs. 223.273` con fecha `2026-11-30` (al ejecutar `auto_match_transfers!` se vinculará como `Transfer`).
- [x] **Desglose del débito Serviweb de `Gs. 660.000` en `Coomecipar LTDA`** — Resuelto mediante la importación del extracto de Coomecipar: `Gs. 624.001` de amortización de capital + `Gs. 35.999` de interés (`30/11/2026`), unificado en el préstamo `Coomecipar` (saldo exacto `Gs. 8.224.238`).
- [x] **Vincular cuenta `"Ahorro Programado"` existente en producción a `"Banco ITAU"`** — Actualizada en producción el `2026-12-05` (`subtype: scheduled_savings`, `linked_account_id -> Banco ITAU`, logo Itaú heredado).
