package py.com.cdco.financespy.widgets

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.os.SystemClock
import android.util.Log
import kotlinx.coroutines.runBlocking
import py.com.cdco.financespy.auth.AndroidTokenStorage
import py.com.cdco.financespy.cache.AndroidDashboardCache
import py.com.cdco.financespy.cache.AndroidOfflineStore
import py.com.cdco.financespy.wallet.WalletCaptureHandler
import py.com.cdco.financespy.wallet.WebhookClient
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Refresca en segundo plano los caches de mercado y portafolio para que los widgets
 * de inversiones (MarketWidgetProvider y PortfolioWidgetProvider) se actualicen
 * automáticamente sin necesidad de abrir la app.
 */
object InvestmentWidgetRefresher {
    private const val TAG = "InvestmentWidgetRefresh"
    private const val MIN_REFRESH_INTERVAL_MS = 60_000L
    private const val PERIODIC_JOB_ID = 7401
    private const val PERIODIC_INTERVAL_MS = 15 * 60 * 1000L

    private val executor = Executors.newSingleThreadExecutor()
    private val inFlight = AtomicBoolean(false)

    @Volatile
    private var lastRefreshElapsedMs: Long = 0L

    fun schedulePeriodicRefresh(context: Context) {
        val appContext = context.applicationContext
        val scheduler = appContext.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler ?: return
        if (scheduler.getPendingJob(PERIODIC_JOB_ID) != null) return

        val component = ComponentName(appContext, InvestmentWidgetRefreshJobService::class.java)
        val job = JobInfo.Builder(PERIODIC_JOB_ID, component)
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setPeriodic(PERIODIC_INTERVAL_MS)
            .setPersisted(false)
            .build()

        runCatching { scheduler.schedule(job) }
    }

    fun refreshIfNeededAsync(
        context: Context,
        pendingResult: BroadcastReceiver.PendingResult? = null,
        onComplete: (() -> Unit)? = null
    ) {
        val now = SystemClock.elapsedRealtime()
        if (lastRefreshElapsedMs > 0L && (now - lastRefreshElapsedMs) < MIN_REFRESH_INTERVAL_MS) {
            pendingResult?.finish()
            onComplete?.invoke()
            return
        }

        if (!inFlight.compareAndSet(false, true)) {
            pendingResult?.finish()
            onComplete?.invoke()
            return
        }

        lastRefreshElapsedMs = now
        val appContext = context.applicationContext

        executor.execute {
            try {
                refreshBlocking(appContext)
            } catch (t: Throwable) {
                Log.w(TAG, "Background widget refresh failed: ${t.message}")
            } finally {
                inFlight.set(false)
                runCatching { pendingResult?.finish() }
                runCatching { onComplete?.invoke() }
            }
        }
    }

    internal fun refreshBlocking(appContext: Context) {
        // Flush any queued bank/Wallet captures first so newly healed or offline
        // transactions land on the server before refreshing widget snapshots.
        runCatching {
            val latch = CountDownLatch(1)
            WalletCaptureHandler.retryPending(appContext) { latch.countDown() }
            latch.await(12, TimeUnit.SECONDS)
        }

        val tokenStorage = AndroidTokenStorage(appContext)
        var token = runBlocking { tokenStorage.accessToken() }
        if (token.isNullOrBlank()) {
            token = refreshAndSaveToken(tokenStorage) ?: return
        }

        var updatedAny = false

        val marketResult = fetchWithTokenRefresh(
            tokenStorage = tokenStorage,
            initialToken = token,
            url = "${WebhookClient.BASE_URL}/api/v1/market_tracker?range=1mo&refresh=1"
        )
        token = marketResult.token
        if (marketResult.body != null) {
            AndroidOfflineStore(appContext).put("cache_market_tracker", marketResult.body)
            updatedAny = true
        }

        val dashboardResult = fetchWithTokenRefresh(
            tokenStorage = tokenStorage,
            initialToken = token,
            url = "${WebhookClient.BASE_URL}/api/v1/dashboard"
        )
        token = dashboardResult.token
        if (dashboardResult.body != null) {
            // AndroidDashboardCache.save triggers WidgetUpdater.updateAll(appContext)
            AndroidDashboardCache(appContext).save(null, dashboardResult.body)
            updatedAny = false // already triggered above
        }

        // Also keep recent transactions & current budget fresh so ExpensesWidgetProvider
        // ("Presupuesto Total | Últimos Movimientos") auto-updates in the background.
        if (WidgetNotificationCacheUpdater.refreshTransactionsAndBudget(appContext, token)) {
            updatedAny = false // AndroidOfflineStore.put already triggered WidgetUpdater.updateAll
        }

        if (updatedAny) {
            WidgetUpdater.updateAll(appContext)
        }
    }

    private data class FetchResult(val body: String?, val token: String)

    private fun fetchWithTokenRefresh(
        tokenStorage: AndroidTokenStorage,
        initialToken: String,
        url: String
    ): FetchResult {
        val first = httpGet(url, initialToken)
        if (first.code == 200) {
            return FetchResult(first.body, initialToken)
        }
        if (first.code != 401) {
            return FetchResult(null, initialToken)
        }

        val latestStored = runBlocking { tokenStorage.accessToken() }
        val retryToken = if (!latestStored.isNullOrBlank() && latestStored != initialToken) {
            latestStored
        } else {
            refreshAndSaveToken(tokenStorage) ?: return FetchResult(null, initialToken)
        }

        val second = httpGet(url, retryToken)
        return FetchResult(if (second.code == 200) second.body else null, retryToken)
    }

    private fun refreshAndSaveToken(tokenStorage: AndroidTokenStorage): String? {
        val refreshToken = runBlocking { tokenStorage.refreshToken() } ?: return null
        val refreshed = WebhookClient.refreshAccessToken(refreshToken) ?: return null
        runBlocking { tokenStorage.save(refreshed.first, refreshed.second) }
        return refreshed.first
    }

    private data class HttpResponse(val code: Int, val body: String?)

    private fun httpGet(urlString: String, token: String): HttpResponse {
        var conn: HttpURLConnection? = null
        return try {
            val connection = URL(urlString).openConnection() as HttpURLConnection
            conn = connection
            connection.requestMethod = "GET"
            connection.setRequestProperty("Authorization", "Bearer $token")
            connection.setRequestProperty("Accept", "application/json")
            connection.connectTimeout = 10_000
            connection.readTimeout = 15_000
            val code = connection.responseCode
            val body = if (code == 200) {
                connection.inputStream.bufferedReader().use { it.readText() }
            } else {
                null
            }
            HttpResponse(code, body)
        } catch (_: Throwable) {
            HttpResponse(-1, null)
        } finally {
            conn?.disconnect()
        }
    }
}

class InvestmentWidgetRefreshJobService : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        InvestmentWidgetRefresher.refreshIfNeededAsync(applicationContext) {
            jobFinished(params, false)
        }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean = false
}
