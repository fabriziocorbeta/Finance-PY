package py.com.cdco.financespy

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import py.com.cdco.financespy.api.FinancePyApi
import py.com.cdco.financespy.api.dto.AccountDto
import py.com.cdco.financespy.api.dto.CashflowSankeyDto
import py.com.cdco.financespy.api.dto.DashboardDto
import py.com.cdco.financespy.api.dto.GoalDto
import py.com.cdco.financespy.api.dto.InvestmentSummaryDto
import py.com.cdco.financespy.api.dto.NetWorthDto
import py.com.cdco.financespy.api.dto.OutflowsDonutDto
import py.com.cdco.financespy.api.dto.PeriodDto
import py.com.cdco.financespy.api.dto.ReceivableDto
import py.com.cdco.financespy.api.dto.RuleDto
import py.com.cdco.financespy.api.dto.TransactionListItemDto
import py.com.cdco.financespy.cache.DashboardCache
import py.com.cdco.financespy.db.AccountDao
import py.com.cdco.financespy.db.AccountEntity
import py.com.cdco.financespy.db.EntryDao
import py.com.cdco.financespy.db.EntryEntity
import py.com.cdco.financespy.db.RuleDao
import py.com.cdco.financespy.db.RuleEntity
import py.com.cdco.financespy.db.RuleRunDao
import py.com.cdco.financespy.db.RuleRunEntity
import py.com.cdco.financespy.db.TransactionDao
import py.com.cdco.financespy.db.TransactionEntity
import py.com.cdco.financespy.screens.DashboardViewModel
import py.com.cdco.financespy.sync.SyncEngine
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** In-memory stand-in for AndroidDashboardCache, same key-collapsing behavior (null -> "default"). */
class FakeDashboardCache : DashboardCache {
    private val store = mutableMapOf<String, String>()
    override fun load(periodKey: String?): String? = store[periodKey ?: "default"]
    override fun save(periodKey: String?, json: String) {
        store[periodKey ?: "default"] = json
    }
}

class DashboardFakeApi : FinancePyApi(io.ktor.client.HttpClient()) {
    var dashboardToReturn: DashboardDto? = null
    var shouldFail: Boolean = false
    var lastRequestedPeriod: String? = null
    var syncDelayMillis: Long = 0

    override suspend fun fetchAllAccounts(): List<AccountDto> {
        delay(syncDelayMillis)
        return emptyList()
    }
    override suspend fun fetchRecentTransactions(startDate: String): List<TransactionListItemDto> = emptyList()
    override suspend fun fetchAllRules(): List<RuleDto> = emptyList()
    override suspend fun fetchAllGoals(): List<GoalDto> = emptyList()
    override suspend fun fetchAllReceivables(): List<ReceivableDto> = emptyList()

    override suspend fun fetchDashboard(period: String?): DashboardDto {
        lastRequestedPeriod = period
        if (shouldFail) {
            throw RuntimeException("Network Error")
        }
        return dashboardToReturn ?: DashboardDto(
            greeting_name = "Fabrizio",
            currency = "PYG",
            period = PeriodDto(key = period ?: "current_month", label = "Mes actual"),
            net_worth = NetWorthDto(amount = 1000000.0, currency = "PYG"),
            cashflow_sankey = CashflowSankeyDto(),
            outflows_donut = OutflowsDonutDto(),
            investment_summary = InvestmentSummaryDto(portfolio_value = 500000.0)
        )
    }
}

@OptIn(ExperimentalCoroutinesApi::class)
class DashboardViewModelTest {
    private val testDispatcher = StandardTestDispatcher()
    private val testScope = TestScope(testDispatcher)
    private val fakeApi = DashboardFakeApi()

    private val dummyAccountDao = object : AccountDao {
        override fun observeAll(): Flow<List<AccountEntity>> = flowOf(emptyList())
        override suspend fun upsertAll(accounts: List<AccountEntity>) {}
        override suspend fun deleteById(id: String) {}
        override suspend fun deleteAllExcept(ids: List<String>) {}
    }

    private val dummyEntryDao = object : EntryDao {
        override fun observeRecent(limit: Int): Flow<List<EntryEntity>> = flowOf(emptyList())
        override fun observeAll(): Flow<List<EntryEntity>> = flowOf(emptyList())
        override fun observeByAccountId(accountId: String): Flow<List<EntryEntity>> = flowOf(emptyList())
        override suspend fun upsertAll(entries: List<EntryEntity>) {}
        override suspend fun deleteStaleWithinWindow(activeIds: List<String>, windowStartDate: String) {}
    }

    private val dummyTransactionDao = object : TransactionDao {
        override suspend fun upsertAll(transactions: List<TransactionEntity>) {}
        override suspend fun getAll(): List<TransactionEntity> = emptyList()
        override suspend fun findById(id: String): TransactionEntity? = null
    }

    private val dummyRuleDao = object : RuleDao {
        override fun observeAll(): Flow<List<RuleEntity>> = flowOf(emptyList())
        override suspend fun findById(id: String): RuleEntity? = null
        override suspend fun upsertAll(rules: List<RuleEntity>) {}
        override suspend fun deleteById(id: String) {}
        override suspend fun deleteAllExcept(ids: List<String>) {}
    }

    private val dummyRuleRunDao = object : RuleRunDao {
        override fun observeByRuleId(ruleId: String): Flow<List<RuleRunEntity>> = flowOf(emptyList())
        override suspend fun upsertAll(ruleRuns: List<RuleRunEntity>) {}
    }

    private val syncEngine = SyncEngine(
        api = fakeApi,
        accountDao = dummyAccountDao,
        entryDao = dummyEntryDao,
        transactionDao = dummyTransactionDao,
        ruleDao = dummyRuleDao,
        ruleRunDao = dummyRuleRunDao,
        currentDateProvider = { "2026-08-10" }
    )

    @BeforeTest
    fun setUp() {
        Dispatchers.setMain(testDispatcher)
    }

    @AfterTest
    fun tearDown() {
        Dispatchers.resetMain()
    }

    @Test
    fun testLoadingDashboardData() = testScope.runTest {
        fakeApi.dashboardToReturn = DashboardDto(
            greeting_name = "Fabrizio",
            currency = "PYG",
            period = PeriodDto(key = "current_month", label = "August 2026"),
            net_worth = NetWorthDto(amount = 5000000.0, currency = "PYG")
        )

        val viewModel = DashboardViewModel(
            scope = this,
            syncEngine = syncEngine,
            api = fakeApi
        )

        testDispatcher.scheduler.advanceUntilIdle()

        val state = viewModel.state.value
        assertFalse(state.isSyncing)
        assertNull(state.syncError)
        assertNotNull(state.dashboard)
        assertEquals("Fabrizio", state.dashboard?.greeting_name)
        assertEquals(5000000.0, state.dashboard?.net_worth?.amount)
        assertEquals("current_month", state.selectedPeriod)
    }

    @Test
    fun testPeriodSelection() = testScope.runTest {
        val viewModel = DashboardViewModel(
            scope = this,
            syncEngine = syncEngine,
            api = fakeApi
        )

        testDispatcher.scheduler.advanceUntilIdle()

        viewModel.selectPeriod("last_30_days")
        testDispatcher.scheduler.advanceUntilIdle()

        assertEquals("last_30_days", fakeApi.lastRequestedPeriod)
        assertEquals("last_30_days", viewModel.state.value.selectedPeriod)

        viewModel.selectPeriod("current_year")
        testDispatcher.scheduler.advanceUntilIdle()

        assertEquals("current_year", fakeApi.lastRequestedPeriod)
        assertEquals("current_year", viewModel.state.value.selectedPeriod)
    }

    @Test
    fun testErrorHandling() = testScope.runTest {
        fakeApi.shouldFail = true

        val viewModel = DashboardViewModel(
            scope = this,
            syncEngine = syncEngine,
            api = fakeApi
        )

        testDispatcher.scheduler.advanceUntilIdle()

        val state = viewModel.state.value
        assertFalse(state.isSyncing)
        // describeForUser() appends "(ExceptionClassName)" for diagnosability
        // (see NetworkErrors.kt) -- this test predates that and was never
        // updated, invisible until CI started actually running these tests.
        assertEquals("Network Error (RuntimeException)", state.syncError)
        assertNull(state.dashboard)
    }

    @Test
    fun testDashboardLoadsWithoutWaitingForSlowSync() = testScope.runTest {
        // Regression guard: the dashboard fetch and the local sync must run
        // concurrently. Before this, refresh() awaited syncEngine.syncAll()
        // before even starting the dashboard fetch, so a slow account sync
        // stalled the dashboard the user is actually looking at, even though
        // it comes from its own independent endpoint.
        fakeApi.syncDelayMillis = 10_000
        fakeApi.dashboardToReturn = DashboardDto(
            greeting_name = "Fabrizio",
            currency = "PYG",
            period = PeriodDto(key = "current_month", label = "August 2026"),
            net_worth = NetWorthDto(amount = 1000.0, currency = "PYG")
        )

        val viewModel = DashboardViewModel(
            scope = this,
            syncEngine = syncEngine,
            api = fakeApi
        )

        // Advance only past the dashboard fetch's own (zero) latency, well
        // short of the 10s the account sync is still stuck on.
        testDispatcher.scheduler.advanceTimeBy(100)
        testDispatcher.scheduler.runCurrent()

        assertNotNull(viewModel.state.value.dashboard, "dashboard should be available without waiting for the slow sync")

        testDispatcher.scheduler.advanceUntilIdle()
    }

    @Test
    fun testColdStartOfflineFallbackUsesCacheSavedWithNoExplicitPeriod() = testScope.runTest {
        // Regression guard: a successful load with no period explicitly
        // selected (selectedPeriod == null, the normal cold-start case)
        // resolves and saves under the server's real period key (e.g.
        // "current_month"), never under the null/"default" key. The NEXT
        // cold start also starts with selectedPeriod == null, so
        // loadFromCache() looked up "default" and always missed -- the
        // offline fallback silently never worked on the one path that
        // matters (opening the app with no signal). Airplane-mode test on
        // the real device (2026-09-30) reproduced exactly this: dashboard
        // showed "sin cuentas" instead of the last known data.
        val cache = FakeDashboardCache()
        fakeApi.dashboardToReturn = DashboardDto(
            greeting_name = "Fabrizio",
            currency = "PYG",
            period = PeriodDto(key = "current_month", label = "Mes actual"),
            net_worth = NetWorthDto(amount = 1000000.0, currency = "PYG")
        )

        val firstLaunch = DashboardViewModel(
            scope = this,
            syncEngine = syncEngine,
            api = fakeApi,
            dashboardCache = cache
        )
        testDispatcher.scheduler.advanceUntilIdle()
        assertNotNull(firstLaunch.state.value.dashboard)

        // Second launch: offline cold start, same cache, no period selected.
        fakeApi.shouldFail = true
        val coldStart = DashboardViewModel(
            scope = this,
            syncEngine = syncEngine,
            api = fakeApi,
            dashboardCache = cache
        )
        // loadFromCache() runs synchronously in init before any dispatch --
        // check immediately, independent of the (failing) network call.
        assertNotNull(coldStart.state.value.dashboard, "cold start with no connectivity should show the last cached dashboard")
        assertEquals("Fabrizio", coldStart.state.value.dashboard?.greeting_name)
        assertTrue(coldStart.state.value.isShowingCachedData)

        testDispatcher.scheduler.advanceUntilIdle()
    }
}
