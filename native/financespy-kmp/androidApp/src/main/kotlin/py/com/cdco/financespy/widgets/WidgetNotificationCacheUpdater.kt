package py.com.cdco.financespy.widgets

import android.content.Context
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import py.com.cdco.financespy.cache.AndroidDashboardCache
import py.com.cdco.financespy.cache.AndroidOfflineStore
import py.com.cdco.financespy.wallet.PendingCapture
import py.com.cdco.financespy.wallet.TransactionNature
import py.com.cdco.financespy.wallet.WebhookClient
import java.net.HttpURLConnection
import java.net.URL
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import kotlin.math.max
import kotlin.math.roundToLong

private const val MAX_CACHED_RECENT_TRANSACTIONS = 10
private const val LOCAL_CAPTURE_ID_PREFIX = "local_"

/**
 * Pure JSON transformation helpers for optimistic widget cache updates.
 * Kept Context-free so they can be unit tested directly on the JVM.
 */
internal fun parseCaptureAmount(rawAmount: String): Double? {
    val cleaned = rawAmount.trim().replace(",", "").replace(" ", "")
    if (cleaned.isEmpty()) return null
    return cleaned.toDoubleOrNull()?.takeIf { it > 0.0 }
}

internal fun prependOptimisticExpenseJson(
    existingArrayJson: String?,
    capture: PendingCapture,
    currency: String = "PYG",
    zoneId: ZoneId = ZoneId.systemDefault()
): String? {
    val amount = parseCaptureAmount(capture.amount) ?: return null
    val isIncome = capture.nature == TransactionNature.INCOME

    val isZeroMinor = currency.uppercase() in setOf("PYG", "GUARANI", "GUARANIES")
    val amountMinor = if (isZeroMinor) amount.roundToLong() else (amount * 100.0).roundToLong()
    val localDate = runCatching {
        Instant.parse(capture.capturedAt).atZone(zoneId).toLocalDate().toString()
    }.getOrElse {
        LocalDate.now(zoneId).toString()
    }

    val localId = "$LOCAL_CAPTURE_ID_PREFIX${capture.id}"
    val merchantName = capture.merchant.trim()
    val defaultFallback = if (isIncome) "Acreditación" else "Gasto"
    val displayName = merchantName.ifEmpty { capture.item.trim().ifEmpty { defaultFallback } }

    val txObj = JSONObject().apply {
        put("id", localId)
        put("date", localDate)
        put("amount_cents", amountMinor)
        put("signed_amount_cents", if (isIncome) amountMinor else -amountMinor)
        put("currency", currency)
        put("name", displayName)
        put("classification", if (isIncome) "income" else "expense")
        put(
            "account",
            JSONObject().apply {
                put("id", capture.accountId ?: "")
                put("name", capture.item)
                put("account_type", if (isIncome) "depository" else "credit_card")
            }
        )
        if (merchantName.isNotEmpty()) {
            put(
                "merchant",
                JSONObject().apply {
                    put("id", "")
                    put("name", merchantName)
                }
            )
        }
        put("created_at", capture.capturedAt)
        put("updated_at", capture.capturedAt)
        put("pending", true)
    }

    val existing = runCatching {
        if (existingArrayJson.isNullOrBlank()) JSONArray() else JSONArray(existingArrayJson)
    }.getOrElse { JSONArray() }

    val updated = JSONArray()
    updated.put(txObj)
    for (i in 0 until existing.length()) {
        if (updated.length() >= MAX_CACHED_RECENT_TRANSACTIONS) break
        val item = existing.optJSONObject(i) ?: continue
        if (item.optString("id", "") == localId) continue
        updated.put(item)
    }
    return updated.toString()
}

internal fun removeOptimisticExpenseJson(existingArrayJson: String?, captureId: String): String? {
    if (existingArrayJson.isNullOrBlank()) return null
    val localId = "$LOCAL_CAPTURE_ID_PREFIX$captureId"
    val existing = runCatching { JSONArray(existingArrayJson) }.getOrNull() ?: return null
    val updated = JSONArray()
    var removed = false
    for (i in 0 until existing.length()) {
        val item = existing.optJSONObject(i) ?: continue
        if (item.optString("id", "") == localId) {
            removed = true
            continue
        }
        updated.put(item)
    }
    return if (removed) updated.toString() else null
}

internal fun adjustCurrentBudgetJson(existingBudgetJson: String?, deltaAmount: Double): String? {
    if (existingBudgetJson.isNullOrBlank() || deltaAmount == 0.0) return null
    val budget = runCatching { JSONObject(existingBudgetJson) }.getOrNull() ?: return null
    val currentActual = budget.optDouble("actual_spending", 0.0)
    val newActual = max(0.0, currentActual + deltaAmount)
    val budgeted = budget.optDouble("budgeted_spending", 0.0)
    val expected = budget.optDouble("expected_income", 0.0)
    val total = when {
        budgeted > 0.0 -> budgeted
        expected > 0.0 -> expected
        else -> 0.0
    }

    budget.put("actual_spending", newActual)
    if (total > 0.0) {
        budget.put("available_to_spend", max(0.0, total - newActual))
        budget.put("percent_of_budget_spent", (newActual / total) * 100.0)
    }
    return budget.toString()
}

internal fun extractRecentExpensesFromApiResponse(responseBody: String): String? {
    val root = runCatching { JSONObject(responseBody) }.getOrNull() ?: return null
    val txArray = root.optJSONArray("transactions") ?: return null
    val movements = mutableListOf<JSONObject>()
    for (i in 0 until txArray.length()) {
        val tx = txArray.optJSONObject(i) ?: continue
        val hasTransfer = tx.optJSONObject("transfer") != null
        val classification = tx.optString("classification", "").lowercase()
        val signedCents = tx.optLong("signed_amount_cents", 0L)
        if (hasTransfer || classification == "expense" || classification == "income" || signedCents != 0L) {
            movements.add(tx)
        }
    }
    movements.sortByDescending { tx ->
        val createdAt = tx.optString("created_at", "")
        if (createdAt.isNotBlank()) createdAt else tx.optString("date", "")
    }
    val seenTransferIds = HashSet<String>()
    val result = JSONArray()
    for (tx in movements) {
        if (result.length() >= MAX_CACHED_RECENT_TRANSACTIONS) break
        val transferId = tx.optJSONObject("transfer")?.optString("id", "").orEmpty()
        if (transferId.isNotEmpty() && !seenTransferIds.add(transferId)) continue
        result.put(tx)
    }
    return result.toString()
}

internal fun extractBudgetDataFromApiResponse(responseBody: String): String? {
    val root = runCatching { JSONObject(responseBody) }.getOrNull() ?: return null
    val data = root.optJSONObject("data") ?: return null
    return data.toString()
}

/**
 * Keeps home screen widgets (ExpensesWidgetProvider and BalanceWidgetProvider)
 * automatically updated when bank/Wallet notifications arrive — both expenses
 * and income accreditations — even in a cold background process.
 */
object WidgetNotificationCacheUpdater {
    private const val TAG = "WidgetNotifCache"
    private const val REFRESH_TIMEOUT_MS = 5_000

    /**
     * Step 1 (immediate, local-only): prepends the captured movement (expense or
     * income accreditation) into `cache_recent_transactions` and, for expenses,
     * increments `cache_current_budget`. Writing through AndroidOfflineStore
     * automatically triggers `WidgetUpdater.updateAll(appContext)`.
     */
    fun recordOptimisticCapture(context: Context, capture: PendingCapture) {
        val amount = parseCaptureAmount(capture.amount) ?: return
        runCatching {
            val store = AndroidOfflineStore(context.applicationContext)
            val updatedTx = prependOptimisticExpenseJson(
                existingArrayJson = store.get("cache_recent_transactions"),
                capture = capture
            )
            if (updatedTx != null) {
                store.put("cache_recent_transactions", updatedTx)
            }

            if (capture.nature == TransactionNature.EXPENSE) {
                val updatedBudget = adjustCurrentBudgetJson(
                    existingBudgetJson = store.get("cache_current_budget"),
                    deltaAmount = amount
                )
                if (updatedBudget != null) {
                    store.put("cache_current_budget", updatedBudget)
                }
            }
        }.onFailure { t ->
            Log.w(TAG, "Failed optimistic widget cache update for capture ${capture.id}", t)
        }
    }

    /**
     * Reverts the optimistic local entry when the backend confirms the capture
     * was a duplicate (already recorded on the server).
     */
    fun revertOptimisticCapture(context: Context, capture: PendingCapture) {
        val amount = parseCaptureAmount(capture.amount) ?: return
        runCatching {
            val store = AndroidOfflineStore(context.applicationContext)
            val updatedTx = removeOptimisticExpenseJson(
                existingArrayJson = store.get("cache_recent_transactions"),
                captureId = capture.id
            )
            if (updatedTx != null) {
                store.put("cache_recent_transactions", updatedTx)
                if (capture.nature == TransactionNature.EXPENSE) {
                    val updatedBudget = adjustCurrentBudgetJson(
                        existingBudgetJson = store.get("cache_current_budget"),
                        deltaAmount = -amount
                    )
                    if (updatedBudget != null) {
                        store.put("cache_current_budget", updatedBudget)
                    }
                }
            }
        }.onFailure { t ->
            Log.w(TAG, "Failed reverting optimistic widget cache for capture ${capture.id}", t)
        }
    }

    /**
     * Step 2 (best-effort after webhook succeeds): fetches the latest page of
     * transactions, current month's budget, and dashboard summary so all home
     * widgets reflect server-assigned categories, liquid balances, and budgets.
     */
    fun refreshFromServerBestEffort(context: Context, accessToken: String) {
        if (accessToken.isBlank()) return
        val appContext = context.applicationContext
        refreshTransactionsAndBudget(appContext, accessToken)

        runCatching {
            val dashboardBody = httpGet("${WebhookClient.BASE_URL}/api/v1/dashboard", accessToken)
            if (!dashboardBody.isNullOrBlank()) {
                AndroidDashboardCache(appContext).save(null, dashboardBody)
            }
        }.onFailure { t ->
            Log.w(TAG, "Best-effort dashboard refresh failed", t)
        }
    }

    internal fun refreshTransactionsAndBudget(context: Context, accessToken: String): Boolean {
        if (accessToken.isBlank()) return false
        val store = AndroidOfflineStore(context.applicationContext)
        var updated = false

        runCatching {
            val txBody = httpGet("${WebhookClient.BASE_URL}/api/v1/transactions?page=1&per_page=15", accessToken)
            val recentJson = txBody?.let { extractRecentExpensesFromApiResponse(it) }
            if (recentJson != null) {
                store.put("cache_recent_transactions", recentJson)
                updated = true
            }
        }.onFailure { t ->
            Log.w(TAG, "Best-effort recent transactions refresh failed", t)
        }

        runCatching {
            val monthParam = LocalDate.now().format(DateTimeFormatter.ofPattern("yyyy-MM"))
            val budgetBody = httpGet("${WebhookClient.BASE_URL}/api/v1/budgets/$monthParam", accessToken)
            val budgetJson = budgetBody?.let { extractBudgetDataFromApiResponse(it) }
            if (budgetJson != null) {
                store.put("cache_budget_$monthParam", budgetJson)
                store.put("cache_current_budget", budgetJson)
                updated = true
            }
        }.onFailure { t ->
            Log.w(TAG, "Best-effort current budget refresh failed", t)
        }

        return updated
    }

    private fun httpGet(url: String, accessToken: String): String? {
        var conn: HttpURLConnection? = null
        return try {
            val connection = URL(url).openConnection() as HttpURLConnection
            conn = connection
            connection.requestMethod = "GET"
            connection.setRequestProperty("Authorization", "Bearer $accessToken")
            connection.setRequestProperty("Accept", "application/json")
            connection.connectTimeout = REFRESH_TIMEOUT_MS
            connection.readTimeout = REFRESH_TIMEOUT_MS
            if (connection.responseCode == 200) {
                connection.inputStream.bufferedReader().use { it.readText() }
            } else {
                null
            }
        } catch (_: Exception) {
            null
        } finally {
            conn?.disconnect()
        }
    }
}
