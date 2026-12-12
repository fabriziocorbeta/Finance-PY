package py.com.cdco.financespy.sync

import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.supervisorScope
import py.com.cdco.financespy.api.FinancePyApi
import py.com.cdco.financespy.api.dto.AccountDto
import py.com.cdco.financespy.api.dto.BudgetDto
import py.com.cdco.financespy.api.dto.ChatDto
import py.com.cdco.financespy.api.dto.DashboardDto
import py.com.cdco.financespy.api.dto.FamilySettingsDto
import py.com.cdco.financespy.api.dto.FleetVehicleDto
import py.com.cdco.financespy.api.dto.GoalDto
import py.com.cdco.financespy.api.dto.MarketTrackerResponseDto
import py.com.cdco.financespy.api.dto.PortfolioHoldingDto
import py.com.cdco.financespy.api.dto.ProductDto
import py.com.cdco.financespy.api.dto.PurchaseOrderDto
import py.com.cdco.financespy.api.dto.RuleDto
import py.com.cdco.financespy.api.dto.SaleDto
import py.com.cdco.financespy.api.dto.TransactionListItemDto
import py.com.cdco.financespy.db.AccountDao
import py.com.cdco.financespy.db.AccountEntity
import py.com.cdco.financespy.db.EntryDao
import py.com.cdco.financespy.db.EntryEntity
import py.com.cdco.financespy.api.dto.ReceivableDto
import py.com.cdco.financespy.db.GoalDao
import py.com.cdco.financespy.db.GoalEntity
import py.com.cdco.financespy.db.ReceivableDao
import py.com.cdco.financespy.db.ReceivableEntity
import py.com.cdco.financespy.db.RuleDao
import py.com.cdco.financespy.db.RuleEntity
import py.com.cdco.financespy.db.RuleRunDao
import py.com.cdco.financespy.db.RuleRunEntity
import py.com.cdco.financespy.db.TransactionDao
import py.com.cdco.financespy.db.TransactionEntity

const val SYNC_WINDOW_DAYS = 90

class SyncEngine(
    private val api: FinancePyApi,
    private val accountDao: AccountDao,
    private val entryDao: EntryDao,
    private val transactionDao: TransactionDao,
    private val ruleDao: RuleDao,
    private val ruleRunDao: RuleRunDao,
    private val goalDao: GoalDao? = null,
    private val receivableDao: ReceivableDao? = null,
    private val offlineStore: OfflineStore? = null,
    private val currentDateProvider: () -> String,
    // Each sync runs inside runCatching (see syncAll) so one failing endpoint
    // doesn't cancel the rest -- but that also made failures invisible. This
    // hook lets the platform log them (e.g. android.util.Log); default no-op.
    private val onSyncFailure: (name: String, error: Throwable) -> Unit = { _, _ -> }
) {
    private val cache = OfflineCache(offlineStore)
    // The 5 syncs hit independent endpoints and write to independent tables
    // (no FK enforced between EntryEntity.accountId and AccountEntity at the
    // Room level, confirmed no @ForeignKey on EntryEntity/TransactionEntity),
    // so there is no correctness reason to run them one after another. Doing
    // so only added up their latencies -- a dashboard refresh waited for the
    // slowest possible sum of 5 sequential requests (plus one more per rule
    // inside syncRules) before the screen could show anything current.
    // supervisorScope (not coroutineScope) + runCatching per sync: a failure in
    // one sync (e.g. receivables returning a 500) must not cancel the other 4
    // in-flight syncs. With plain coroutineScope, one child throwing cancels
    // every sibling, so a single flaky endpoint would silently wipe out local
    // data that *did* sync successfully this round.
    suspend fun syncAll(): Result<Unit> = supervisorScope {
        val accounts = async { runCatching { syncAccounts() } }
        val transactions = async { runCatching { syncTransactions() } }
        val rules = async { runCatching { syncRules() } }
        val goals = async { runCatching { syncGoals() } }
        val receivables = async { runCatching { syncReceivables() } }
        val supplementary = async { runCatching { syncSupplementaryCaches() } }

        val failures = listOf(
            "accounts" to accounts,
            "transactions" to transactions,
            "rules" to rules,
            "goals" to goals,
            "receivables" to receivables
        ).mapNotNull { (name, deferred) ->
            deferred.await().exceptionOrNull()?.also { error ->
                runCatching { onSyncFailure(name, error) }
            }
        }
        supplementary.await()

        if (failures.isEmpty()) {
            Result.success(Unit)
        } else {
            val primary = failures.first()
            failures.drop(1).forEach { primary.addSuppressed(it) }
            Result.failure(primary)
        }
    }

    private suspend fun syncAccounts() {
        val remote = api.fetchAllAccounts()
        accountDao.upsertAll(remote.map { it.toEntity() })
        // An empty remote list is never trusted as "the user has no accounts":
        // deleteAllExcept(emptyList()) wipes the whole table, and Wallet/SMS
        // capture (AccountMapping) depends on these rows to resolve a card to
        // an account. Seen live 2026-12: local accounts = 0 while 172 entries
        // referenced 15 accounts, so every capture was queued unresolved.
        if (remote.isNotEmpty()) {
            accountDao.deleteAllExcept(remote.map { it.id })
            cache.putList(OfflineCacheKeys.ACCOUNTS_LIST, AccountDto.serializer(), remote)
        }
    }

    private suspend fun syncTransactions() {
        val startDate = subtractDays(currentDateProvider(), SYNC_WINDOW_DAYS)
        val remote = api.fetchRecentTransactions(startDate)
        entryDao.upsertAll(remote.map { it.toEntryEntity() })
        transactionDao.upsertAll(remote.map { it.toTransactionEntity() })
        entryDao.deleteStaleWithinWindow(remote.map { it.id }, startDate)
        val seenTransferIds = HashSet<String>()
        val recentMovements = remote
            .filter {
                it.transfer != null ||
                    it.classification.lowercase() in setOf("expense", "income") ||
                    it.signed_amount_cents != 0L
            }
            .sortedByDescending { it.created_at.ifBlank { it.date } }
            .filter { tx ->
                val transferId = tx.transfer?.id
                transferId.isNullOrBlank() || seenTransferIds.add(transferId)
            }
            .take(10)
        cache.putList(OfflineCacheKeys.RECENT_TRANSACTIONS, TransactionListItemDto.serializer(), recentMovements)
    }

    private suspend fun syncRules() {
        val remote = api.fetchAllRules()
        val entities = remote.mapNotNull { it.toEntityOrNull() }
        ruleDao.upsertAll(entities)
        ruleDao.deleteAllExcept(entities.map { it.id })
        // One fetchRuleRuns call per rule, same reasoning as syncAll: these are
        // independent requests with no ordering dependency between them.
        coroutineScope {
            remote.map { rule ->
                async {
                    val runs = runCatching { api.fetchRuleRuns(rule.id) }.getOrNull().orEmpty()
                    ruleRunDao.upsertAll(runs.map {
                        RuleRunEntity(
                            id = it.id, ruleId = it.rule_id, status = it.status,
                            executionType = it.execution_type, executedAt = it.executed_at ?: ""
                        )
                    })
                }
            }.forEach { it.await() }
        }
    }

    suspend fun syncGoals() {
        val dao = goalDao ?: return
        val remote = api.fetchAllGoals()
        val entities = remote.map { it.toEntity() }
        dao.upsertAll(entities)
        dao.deleteAllExcept(entities.map { it.id })
    }

    suspend fun syncReceivables() {
        val dao = receivableDao ?: return
        val remote = api.fetchAllReceivables()
        val entities = remote.map { it.toEntity() }
        dao.upsertAll(entities)
        dao.deleteAllExcept(entities.map { it.id })
    }

    private suspend fun syncSupplementaryCaches() = coroutineScope {
        if (offlineStore == null) return@coroutineScope
        val currentBudgetParam = currentDateProvider().take(7)

        // Fetch family settings first so we only hit ERP/business endpoints when
        // business_mode_enabled is active (avoids 403 noise on personal accounts).
        val familySettings = runCatching {
            api.fetchFamilySettings().also {
                cache.put(OfflineCacheKeys.FAMILY_SETTINGS, FamilySettingsDto.serializer(), it)
            }
        }.getOrNull() ?: cache.get(OfflineCacheKeys.FAMILY_SETTINGS, FamilySettingsDto.serializer())

        val tasks = mutableListOf(
            async { runCatching { cache.putList(OfflineCacheKeys.FLEET_VEHICLES_LIST, FleetVehicleDto.serializer(), api.fetchFleetVehicles()) } },
            async { runCatching { cache.putList(OfflineCacheKeys.CHATS_LIST, ChatDto.serializer(), api.fetchChats(page = 1).chats) } },
            async { runCatching { cache.putList(OfflineCacheKeys.HOLDINGS_LIST, PortfolioHoldingDto.serializer(), api.fetchAllHoldings()) } },
            async { runCatching { cache.put(OfflineCacheKeys.DASHBOARD_DTO, DashboardDto.serializer(), api.fetchDashboard()) } },
            async { runCatching { cache.put(OfflineCacheKeys.MARKET_TRACKER, MarketTrackerResponseDto.serializer(), api.fetchMarketTracker()) } },
            async {
                runCatching {
                    val b = api.fetchBudget(currentBudgetParam)
                    cache.put(OfflineCacheKeys.budget(currentBudgetParam), BudgetDto.serializer(), b)
                    cache.put(OfflineCacheKeys.CURRENT_BUDGET, BudgetDto.serializer(), b)
                }
            }
        )
        if (familySettings?.business_mode_enabled == true) {
            tasks += async { runCatching { cache.putList(OfflineCacheKeys.PRODUCTS_LIST, ProductDto.serializer(), api.fetchAllProducts()) } }
            tasks += async { runCatching { cache.putList(OfflineCacheKeys.SALES_LIST, SaleDto.serializer(), api.fetchAllSales()) } }
            tasks += async { runCatching { cache.putList(OfflineCacheKeys.PURCHASE_ORDERS_LIST, PurchaseOrderDto.serializer(), api.fetchAllPurchaseOrders()) } }
        }
        tasks.forEach { it.await() }
    }
}

internal fun AccountDto.toEntity() = AccountEntity(
    id = id, name = name, balanceCents = balance_cents, cashBalanceCents = cash_balance_cents,
    currency = currency, classification = classification, accountType = account_type,
    subtype = subtype, status = status, updatedAt = updated_at,
    cardIdentifier = card_identifier, institutionName = institution_name,
    institutionDomain = institution_domain, linkedAccountId = linked_account_id,
    isScheduledSavings = is_scheduled_savings, frozenBalanceCents = frozen_balance_cents
)

private fun TransactionListItemDto.toEntryEntity() = EntryEntity(
    id = id, accountId = account.id, date = date, name = name, amountCents = signed_amount_cents,
    currency = currency, entryableType = "Transaction", entryableId = id,
    parentEntryId = null, transferId = transfer?.id, updatedAt = updated_at
)

private fun TransactionListItemDto.toTransactionEntity() = TransactionEntity(
    id = id, categoryId = category?.id, categoryName = category?.name,
    merchantId = merchant?.id, merchantName = merchant?.name,
    kind = if (transfer != null) "transfer" else "standard"
)

private fun GoalDto.toEntity() = GoalEntity(
    id = id,
    name = name,
    targetAmount = target_amount ?: "0",
    currency = currency ?: "USD",
    targetDate = target_date,
    color = color,
    icon = icon,
    notes = notes,
    state = state,
    progressBasis = progress_basis,
    currentBalance = current_balance,
    currentBalanceCents = current_balance_cents,
    remainingAmount = remaining_amount,
    remainingAmountCents = remaining_amount_cents,
    progressPercent = progress_percent,
    pace = pace,
    status = status,
    monthsRemaining = months_remaining,
    catchUpDelta = catch_up_delta,
    updatedAt = null
)

private fun ReceivableDto.toEntity() = ReceivableEntity(
    id = id,
    name = name ?: "(sin nombre)",
    totalAmount = total_amount ?: 0.0,
    balance = balance ?: 0.0,
    balanceCents = balance_cents ?: 0L,
    originalBalance = original_balance ?: 0.0,
    originalBalanceCents = original_balance_cents ?: 0L,
    paidAmount = paid_amount ?: 0.0,
    paidAmountCents = paid_amount_cents ?: 0L,
    percentPaid = percent_paid ?: 0.0,
    installmentCount = installment_count,
    dueDay = due_day,
    firstDueDate = first_due_date,
    currency = currency ?: "PYG",
    notes = notes,
    updatedAt = updated_at ?: "",
    installmentScheduleJson = installment_schedule?.let { kotlinx.serialization.json.Json.encodeToString(kotlinx.serialization.builtins.ListSerializer(py.com.cdco.financespy.api.dto.InstallmentDto.serializer()), it) }
)

// Wave 1b solo soporta reglas de 1 condicion + 1 accion (ver spec). Una regla real
// del server con 0 o >1 condiciones/acciones (creada por la web, fuera del alcance
// de este cliente) no se puede representar en el schema aplanado de RuleEntity —
// se omite del sync en vez de crashear o truncar datos silenciosamente mal.
private fun RuleDto.toEntityOrNull(): RuleEntity? {
    val condition = conditions.firstOrNull() ?: return null
    val action = actions.firstOrNull() ?: return null
    if (conditions.size > 1 || actions.size > 1) return null
    return RuleEntity(
        id = id, name = name, resourceType = resource_type, active = active,
        conditionType = condition.condition_type, conditionOperator = condition.operator,
        conditionValue = condition.value ?: "",
        actionType = action.action_type, actionValue = action.value ?: "",
        updatedAt = updated_at
    )
}
