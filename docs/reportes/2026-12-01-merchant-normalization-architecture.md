# Arquitectura Unificada: Normalización Determinista de Gastos y Mapeo de Entidades (Finance-PY)

**Fecha:** 2026-12-01  
**Estado:** Fases 1 y 2 implementadas (schema, modelos, `TransactionNormalizer`, caché Redis, integraciones, cola de revisión manual y CRUD UI)

## 1. Decisiones de Unificación
Se combinó la arquitectura relacional de la Propuesta 2 con los mecanismos operativos de la Propuesta 1:
- **Reutilización de `merchants` (STI):** En lugar de crear una tabla paralela `MerchantReference`, se extendió `merchants` con `legal_name`, `commercial_name`, `tax_id` y `metadata` (JSONB).
- **Alias deterministas con categoría y catálogo (`merchant_aliases`):** Soporta alias globales (`family_id: nil`) y por familia (`family_id` prevalece siempre sobre global), `match_type` (`exact`, `prefix`, `contains`, `regex` con `Regexp.timeout` anti-ReDoS), `priority`, `default_category_id` (FK a `categories`, en lugar de string libre) y `default_catalog_item_id`.
- **Catálogo de productos (`merchant_catalog_items`):** Define `commercial_item_name`, `unit_of_measure`, `reference_unit_price`, `price_tolerance_pct`, `currency` y `effective_from`. La inferencia de cantidad se marca explícitamente con `estimated: true` en `Transaction#extra["normalization"]`.
- **Caché en Redis (`Rails.cache`):** `TransactionNormalizer` cachea los alias activos por familia (`transaction_normalizer:aliases:v1:family:<id>`) y globales (`...:global`) por 1 hora, con invalidación automática vía `after_commit` en `MerchantAlias` y `MerchantCatalogItem`.
- **Cola de revisión manual liviana:** Las descripciones sin match se marcan en `Transaction#extra["normalization"]` con `status: "unmatched"`, `needs_review: true` y `pipeline_stage: "manual_review_queue"`, consultables con `Transaction.unmatched_normalization` y re-procesables con `TransactionNormalizer#backfill_unmatched!`.

## 2. Integración en el Pipeline de Finance-PY
1. **`StatementParser::TransactionBuilder`**: Normaliza cada transacción al construirla desde extractos bancarios/PDF, antes de persistir.
2. **`AndroidPurchase::WebhookProcessor`**: Normaliza compras capturadas desde notificaciones Android antes de caer en el fallback de palabras clave de combustible.
3. **`Family::AutoMerchantDetector`**: Ejecuta `TransactionNormalizer` **antes** de invocar el LLM (`OpenAI::Client` / NVIDIA NIM), resolviendo determinísticamente los comercios conocidos sin gastar tokens ni quedar bloqueado por errores 503.
4. **Respeto a `Enrichable` / `locked_attributes`**: Nunca sobreescribe `merchant_id` ni `category_id` bloqueados por el usuario ni reemplaza un `FamilyMerchant` ya asignado.

## 3. Script SQL de RLS para Producción (Ejecutar con rol privilegiado)
> [!IMPORTANT]
> Siguiendo la política de migraciones de Finance-PY, las sentencias `ENABLE ROW LEVEL SECURITY` y `CREATE POLICY` **no** se incluyen en `db/migrate/20261201000000_create_merchant_normalization_tables.rb`. Aplicar este bloque en PostgreSQL de producción tras ejecutar `db:migrate`:

```sql
ALTER TABLE public.merchant_catalog_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_catalog_items FORCE ROW LEVEL SECURITY;

CREATE POLICY merchant_catalog_items_select_policy ON public.merchant_catalog_items
  FOR SELECT
  USING (family_id IS NULL OR family_id = public.current_family_id());

CREATE POLICY merchant_catalog_items_modify_policy ON public.merchant_catalog_items
  FOR ALL
  USING (family_id = public.current_family_id())
  WITH CHECK (family_id = public.current_family_id());

ALTER TABLE public.merchant_aliases ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.merchant_aliases FORCE ROW LEVEL SECURITY;

CREATE POLICY merchant_aliases_select_policy ON public.merchant_aliases
  FOR SELECT
  USING (family_id IS NULL OR family_id = public.current_family_id());

CREATE POLICY merchant_aliases_modify_policy ON public.merchant_aliases
  FOR ALL
  USING (family_id = public.current_family_id())
  WITH CHECK (family_id = public.current_family_id());
```

## 4. UI de Administración y Cola de Revisión Manual (Fase 2)
- **`MerchantNormalizationsController`** (`GET /merchant_normalizations`, `POST /merchant_normalizations/backfill`): Muestra estadísticas, descripciones agrupadas en cola de revisión manual (`Transaction.unmatched_normalization`) con mapeo en 1 clic, tabla de alias deterministas y catálogo de productos.
- **`MerchantAliasesController` & `MerchantCatalogItemsController`**: CRUD completo en modales (`DS::Dialog`) protegido por familia (`Current.family` + `Merchant.available_for_family`), con backfill inmediato (`apply_backfill=1`) o vía `MerchantNormalizationBackfillJob` cuando supera 250 transacciones.
- **`FamilyMerchantsController`**: Permite editar `commercial_name`, `legal_name` y `tax_id` (RUC) directamente sobre el comercio.
- **Listado de transacciones (`transactions/_transaction.html.erb`)**: Muestra el ítem y la cantidad estimada inferida cuando está disponible en `extra["normalization"]`.

## 5. Próximos Pasos Sugeridos (Fase 3)
- Integración opcional entre `Transaction#extra["normalization"]` (cuando `unit_of_measure == "liter"`) y borradores de `FuelLog`.
