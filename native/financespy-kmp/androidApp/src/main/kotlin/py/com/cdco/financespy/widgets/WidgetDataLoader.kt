package py.com.cdco.financespy.widgets

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import org.json.JSONArray
import org.json.JSONObject
import py.com.cdco.financespy.cache.AndroidDashboardCache
import py.com.cdco.financespy.cache.AndroidOfflineStore
import java.time.Instant
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter

internal data class WidgetCategoryItem(
    val name: String,
    val amount: Double,
    val currency: String,
    val percentage: Double?
)

internal data class WidgetMovementItem(
    val title: String,
    val subtitle: String,
    val dateLabel: String,
    val amount: Double,
    val currency: String,
    val iconType: String,
    val isIncome: Boolean = false,
    val isTransfer: Boolean = false
)

internal data class WidgetSnapshot(
    val currency: String,
    val periodLabel: String,
    val availableAmount: Double,
    val liquidAccountsCount: Int,
    val liabilitiesAmount: Double,
    val netWorthAmount: Double,
    val netWorthTrendPercent: String?,
    val outflowsTotal: Double,
    val outflowsCurrency: String,
    val topCategories: List<WidgetCategoryItem>,
    val budgetTotal: Double = 0.0,
    val budgetSpent: Double = 0.0,
    val budgetRemaining: Double = 0.0,
    val budgetPercentUsed: Int = 0,
    val recentMovements: List<WidgetMovementItem> = emptyList()
)

internal data class MarketQuoteItem(
    val ticker: String,
    val name: String,
    val currency: String,
    val currentPrice: Double?,
    val change: Double?,
    val changePercent: Double?
)

internal data class MarketWidgetSnapshot(
    val indices: List<MarketQuoteItem>,
    val watchlist: List<MarketQuoteItem>,
    val holdings: List<MarketQuoteItem>
) {
    val combinedDisplayItems: List<MarketQuoteItem>
        get() {
            val seen = HashSet<String>()
            val result = mutableListOf<MarketQuoteItem>()
            // Prioritize user's watchlist first (Yahoo Finance style), then major indices
            val ordered = watchlist + indices + holdings
            for (item in ordered) {
                val key = item.ticker.uppercase()
                if (key !in seen) {
                    seen.add(key)
                    result.add(item)
                }
            }
            return result
        }
}

internal data class PortfolioHoldingItem(
    val ticker: String,
    val name: String,
    val value: Double,
    val currency: String,
    val returnPercentFormatted: String?,
    val isPositive: Boolean
)

internal data class PortfolioWidgetSnapshot(
    val portfolioValue: Double,
    val currency: String,
    val unrealizedValue: Double?,
    val unrealizedPercentFormatted: String?,
    val isPositive: Boolean,
    val topHoldings: List<PortfolioHoldingItem>
)

internal object WidgetDataLoader {
    private val fallbackPeriods = listOf<String?>(null, "30d", "this_month", "last_30_days", "90d", "1y")

    fun loadSnapshot(context: Context): WidgetSnapshot? {
        return try {
            val cache = AndroidDashboardCache(context.applicationContext)
            val raw = fallbackPeriods.firstNotNullOfOrNull { period ->
                cache.load(period)?.takeIf { it.isNotBlank() }
            }
            val offlineStore = AndroidOfflineStore(context.applicationContext)
            val rawBudget = offlineStore.get("cache_current_budget")
            val rawRecentTx = offlineStore.get("cache_recent_transactions")

            if (raw == null && rawBudget.isNullOrBlank() && rawRecentTx.isNullOrBlank()) {
                return null
            }

            val root = raw?.let { JSONObject(it) }
            val currency = root?.optString("currency", "PYG")?.ifBlank { "PYG" } ?: "PYG"
            val periodLabel = root?.optJSONObject("period")?.optString("label", "")?.ifBlank { null } ?: "Período"

            val netWorthObj = root?.optJSONObject("net_worth")
            val netWorthAmount = netWorthObj?.optDouble("amount", 0.0) ?: 0.0
            val trendPercent = netWorthObj?.optJSONObject("trend")
                ?.optString("percent_formatted", "")
                ?.ifBlank { null }

            var liquidTotal = 0.0
            var liquidCount = 0
            var liabilitiesTotal = 0.0

            val groups = root?.optJSONObject("balance_sheet")?.optJSONArray("classification_groups")
            if (groups != null) {
                for (i in 0 until groups.length()) {
                    val cg = groups.optJSONObject(i) ?: continue
                    val classification = cg.optString("classification", "").lowercase()
                    if (classification == "liability") {
                        liabilitiesTotal += kotlin.math.abs(cg.optDouble("total", 0.0))
                        continue
                    }

                    val accountGroups = cg.optJSONArray("account_groups") ?: continue
                    for (j in 0 until accountGroups.length()) {
                        val ag = accountGroups.optJSONObject(j) ?: continue
                        val key = ag.optString("key", "").lowercase()
                        val name = ag.optString("name", "").lowercase()
                        val isLiquid = key in setOf("depository", "cash", "checking", "savings") ||
                            name.contains("efectivo") || name.contains("banco") || name.contains("cash") ||
                            name.contains("depósito") || name.contains("deposito")
                        if (isLiquid) {
                            liquidTotal += ag.optDouble("total", 0.0)
                            liquidCount += ag.optJSONArray("accounts")?.length() ?: 0
                        }
                    }
                }
            }

            val availableAmount = liquidTotal

            val outflowsObj = root?.optJSONObject("outflows_donut")
            val outflowsTotal = outflowsObj?.optDouble("total", 0.0) ?: 0.0
            val outflowsCurrency = outflowsObj?.optString("currency", currency)?.ifBlank { currency } ?: currency
            val categories = mutableListOf<WidgetCategoryItem>()
            val catArray = outflowsObj?.optJSONArray("categories")
            if (catArray != null) {
                for (i in 0 until minOf(catArray.length(), 3)) {
                    val cat = catArray.optJSONObject(i) ?: continue
                    val name = cat.optString("name", "")
                    if (name.isBlank()) continue
                    val amount = cat.optDouble("amount", 0.0)
                    val catCurrency = cat.optString("currency", outflowsCurrency).ifBlank { outflowsCurrency }
                    val pct = if (cat.has("percentage") && !cat.isNull("percentage")) {
                        cat.optDouble("percentage")
                    } else {
                        null
                    }
                    categories.add(WidgetCategoryItem(name, amount, catCurrency, pct))
                }
            }

            var budgetTotal = 0.0
            var budgetSpent = outflowsTotal
            var budgetRemaining = 0.0
            var budgetPercentUsed = 0

            if (!rawBudget.isNullOrBlank()) {
                runCatching {
                    val bObj = JSONObject(rawBudget)
                    val budgeted = bObj.optDouble("budgeted_spending", 0.0)
                    val expected = bObj.optDouble("expected_income", 0.0)
                    val actual = bObj.optDouble("actual_spending", 0.0)
                    val avail = if (bObj.has("available_to_spend") && !bObj.isNull("available_to_spend")) {
                        bObj.optDouble("available_to_spend", 0.0)
                    } else {
                        Double.NaN
                    }
                    val pct = if (bObj.has("percent_of_budget_spent") && !bObj.isNull("percent_of_budget_spent")) {
                        bObj.optDouble("percent_of_budget_spent", 0.0)
                    } else {
                        Double.NaN
                    }

                    budgetTotal = when {
                        budgeted > 0.0 -> budgeted
                        expected > 0.0 -> expected
                        else -> 0.0
                    }
                    if (actual > 0.0) {
                        budgetSpent = actual
                    }
                    budgetRemaining = if (!avail.isNaN() && avail >= 0.0) {
                        avail
                    } else {
                        kotlin.math.max(0.0, budgetTotal - budgetSpent)
                    }
                    if (!pct.isNaN() && pct > 0.0) {
                        budgetPercentUsed = kotlin.math.round(pct).toInt().coerceIn(0, 100)
                    }
                }
            }

            if (budgetTotal <= 0.0) {
                budgetTotal = budgetSpent + kotlin.math.max(0.0, availableAmount)
                budgetRemaining = kotlin.math.max(0.0, availableAmount)
            }
            if (budgetPercentUsed <= 0 && budgetTotal > 0.0) {
                budgetPercentUsed = kotlin.math.round((budgetSpent / budgetTotal) * 100.0).toInt().coerceIn(0, 100)
            }

            val movements = mutableListOf<WidgetMovementItem>()
            if (!rawRecentTx.isNullOrBlank()) {
                runCatching {
                    val txArr = JSONArray(rawRecentTx)
                    for (i in 0 until minOf(txArr.length(), 3)) {
                        val tx = txArr.optJSONObject(i) ?: continue
                        val txName = tx.optString("name", "").trim()
                        val catObj = tx.optJSONObject("category")
                        val catName = catObj?.optString("name", "")?.trim().orEmpty()
                        val merchantName = tx.optJSONObject("merchant")?.optString("name", "")?.trim().orEmpty()
                        val accountName = tx.optJSONObject("account")?.optString("name", "")?.trim().orEmpty()
                        val transferObj = tx.optJSONObject("transfer")
                        val isTransfer = transferObj != null
                        val otherAccountName = transferObj?.optJSONObject("other_account")?.optString("name", "")?.trim().orEmpty()
                        val classification = tx.optString("classification", "").lowercase()
                        val signedCents = tx.optLong("signed_amount_cents", 0L)
                        val isIncome = !isTransfer && (classification == "income" || signedCents > 0L)
                        val isOutflow = classification == "expense" || signedCents < 0L

                        val title = when {
                            isTransfer -> txName.ifEmpty { "Transferencia" }
                            catName.isNotEmpty() -> catName
                            merchantName.isNotEmpty() -> merchantName
                            txName.isNotEmpty() -> txName
                            isIncome -> "Acreditación"
                            else -> "Movimiento"
                        }
                        val subtitle = if (isTransfer) {
                            val fromAcc = if (isOutflow) accountName else otherAccountName
                            val toAcc = if (isOutflow) otherAccountName else accountName
                            when {
                                fromAcc.isNotEmpty() && toAcc.isNotEmpty() -> "$fromAcc → $toAcc"
                                accountName.isNotEmpty() -> accountName
                                otherAccountName.isNotEmpty() -> otherAccountName
                                else -> "Entre cuentas"
                            }
                        } else {
                            when {
                                txName.isNotEmpty() && txName != title -> txName
                                merchantName.isNotEmpty() && merchantName != title -> merchantName
                                accountName.isNotEmpty() -> accountName
                                txName.isNotEmpty() -> txName
                                catName.isNotEmpty() -> catName
                                else -> title
                            }
                        }
                        val txCurrRaw = tx.optString("currency", outflowsCurrency)
                        val txCurr = if (txCurrRaw.isBlank()) outflowsCurrency else txCurrRaw
                        val rawCents = kotlin.math.abs(tx.optLong("amount_cents", 0L))
                        val isZeroMinor = txCurr.uppercase() in listOf("PYG", "GUARANI", "GUARANIES")
                        val txAmount = if (isZeroMinor) rawCents.toDouble() else rawCents.toDouble() / 100.0
                        val createdStr = tx.optString("created_at", "")
                        val dateStr = if (createdStr.isNotBlank()) createdStr else tx.optString("date", "")

                        movements.add(
                            WidgetMovementItem(
                                title = title,
                                subtitle = subtitle,
                                dateLabel = formatShortDateLabel(dateStr, periodLabel),
                                amount = txAmount,
                                currency = txCurr,
                                iconType = when {
                                    isTransfer -> "transfer"
                                    isIncome -> "income"
                                    else -> inferIconType(title, subtitle)
                                },
                                isIncome = isIncome,
                                isTransfer = isTransfer
                            )
                        )
                    }
                }
            }

            if (movements.isEmpty()) {
                for (i in 0 until minOf(categories.size, 3)) {
                    val cat = categories[i]
                    val pctLabel = cat.percentage?.let { "${it.toInt()}% del gasto" } ?: periodLabel
                    movements.add(
                        WidgetMovementItem(
                            title = cat.name,
                            subtitle = cat.name,
                            dateLabel = pctLabel,
                            amount = cat.amount,
                            currency = cat.currency,
                            iconType = inferIconType(cat.name, cat.name)
                        )
                    )
                }
            }

            WidgetSnapshot(
                currency = currency,
                periodLabel = periodLabel,
                availableAmount = availableAmount,
                liquidAccountsCount = liquidCount,
                liabilitiesAmount = liabilitiesTotal,
                netWorthAmount = netWorthAmount,
                netWorthTrendPercent = trendPercent,
                outflowsTotal = outflowsTotal,
                outflowsCurrency = outflowsCurrency,
                topCategories = categories,
                budgetTotal = budgetTotal,
                budgetSpent = budgetSpent,
                budgetRemaining = budgetRemaining,
                budgetPercentUsed = budgetPercentUsed,
                recentMovements = movements
            )
        } catch (_: Throwable) {
            null
        }
    }

    fun loadMarketSnapshot(context: Context): MarketWidgetSnapshot? {
        return try {
            val raw = AndroidOfflineStore(context.applicationContext)
                .get("cache_market_tracker")
                ?.takeIf { it.isNotBlank() }
                ?: return null
            val root = JSONObject(raw)
            MarketWidgetSnapshot(
                indices = parseQuoteArray(root.optJSONArray("index_quotes")),
                watchlist = parseQuoteArray(root.optJSONArray("watchlist_quotes")),
                holdings = parseQuoteArray(root.optJSONArray("holding_quotes"))
            )
        } catch (_: Throwable) {
            null
        }
    }

    fun loadPortfolioSnapshot(context: Context): PortfolioWidgetSnapshot? {
        return try {
            val cache = AndroidDashboardCache(context.applicationContext)
            val raw = fallbackPeriods.firstNotNullOfOrNull { period ->
                cache.load(period)?.takeIf { it.isNotBlank() }
            } ?: return null

            val root = JSONObject(raw)
            val currency = root.optString("currency", "PYG").ifBlank { "PYG" }
            val summary = root.optJSONObject("investment_summary") ?: return null
            val invCurrency = summary.optString("currency", currency).ifBlank { currency }
            val portfolioValue = summary.optDouble("portfolio_value", 0.0)

            val gains = summary.optJSONObject("unrealized_gains")
            val unrealizedValue = if (gains != null && gains.has("value") && !gains.isNull("value")) {
                gains.optDouble("value")
            } else {
                null
            }
            val unrealizedPct = gains?.optString("percent_formatted", "")?.ifBlank { null }
            val isPositive = (unrealizedValue ?: 0.0) >= 0.0

            val holdingsList = mutableListOf<PortfolioHoldingItem>()
            val arr = summary.optJSONArray("top_holdings")
            if (arr != null) {
                for (i in 0 until minOf(arr.length(), 4)) {
                    val h = arr.optJSONObject(i) ?: continue
                    val ticker = h.optString("ticker", "").trim()
                    if (ticker.isEmpty()) continue
                    val name = h.optString("name", ticker).ifBlank { ticker }
                    val value = h.optDouble("value", 0.0)
                    val hCurrency = h.optString("currency", invCurrency).ifBlank { invCurrency }
                    val retPct = h.optString("return_percent_formatted", "").ifBlank { null }
                    val retPositive = !(retPct?.trim()?.startsWith("-") ?: false)
                    holdingsList.add(
                        PortfolioHoldingItem(
                            ticker = ticker,
                            name = name,
                            value = value,
                            currency = hCurrency,
                            returnPercentFormatted = retPct,
                            isPositive = retPositive
                        )
                    )
                }
            }

            PortfolioWidgetSnapshot(
                portfolioValue = portfolioValue,
                currency = invCurrency,
                unrealizedValue = unrealizedValue,
                unrealizedPercentFormatted = unrealizedPct,
                isPositive = isPositive,
                topHoldings = holdingsList
            )
        } catch (_: Throwable) {
            null
        }
    }

    private fun parseQuoteArray(arr: JSONArray?): List<MarketQuoteItem> {
        if (arr == null) return emptyList()
        val list = mutableListOf<MarketQuoteItem>()
        for (i in 0 until arr.length()) {
            val obj = arr.optJSONObject(i) ?: continue
            val ticker = obj.optString("ticker", "").trim()
            if (ticker.isEmpty()) continue
            val name = obj.optString("name", ticker).ifBlank { ticker }
            val currency = obj.optString("currency", "USD").ifBlank { "USD" }
            val currentPrice = if (obj.has("current_price") && !obj.isNull("current_price")) {
                obj.optDouble("current_price")
            } else {
                null
            }
            val change = if (obj.has("change") && !obj.isNull("change")) {
                obj.optDouble("change")
            } else {
                null
            }
            val changePct = if (obj.has("change_percent") && !obj.isNull("change_percent")) {
                obj.optDouble("change_percent")
            } else {
                null
            }
            list.add(MarketQuoteItem(ticker, name, currency, currentPrice, change, changePct))
        }
        return list
    }

    private fun inferIconType(title: String, subtitle: String): String {
        val combined = "$title $subtitle".lowercase()
        return when {
            combined.contains("combustible") || combined.contains("petro") || combined.contains("shell") ||
                combined.contains("nafta") || combined.contains("auto") || combined.contains("flota") ||
                combined.contains("transporte") || combined.contains("uber") -> "fuel"
            combined.contains("cafe") || combined.contains("café") || combined.contains("restaur") ||
                combined.contains("comida") || combined.contains("snack") || combined.contains("bar") ||
                combined.contains("almuerzo") || combined.contains("cena") -> "coffee"
            else -> "bag"
        }
    }

    internal fun formatShortDateLabel(
        rawIsoOrDate: String,
        fallback: String,
        zoneId: ZoneId = ZoneId.systemDefault()
    ): String {
        if (rawIsoOrDate.length < 10) return fallback
        val months = arrayOf("Ene", "Feb", "Mar", "Abr", "May", "Jun", "Jul", "Ago", "Sep", "Oct", "Nov", "Dic")

        if (rawIsoOrDate.contains("T")) {
            val zoned = runCatching {
                Instant.parse(rawIsoOrDate).atZone(zoneId)
            }.recoverCatching {
                OffsetDateTime.parse(rawIsoOrDate).atZoneSameInstant(zoneId)
            }.getOrNull()

            if (zoned != null) {
                val monthName = months.getOrNull(zoned.monthValue - 1) ?: return fallback
                val timePart = zoned.format(DateTimeFormatter.ofPattern("HH:mm"))
                return "${zoned.dayOfMonth} $monthName, $timePart"
            }
        }

        return try {
            val monthIdx = rawIsoOrDate.substring(5, 7).toIntOrNull()?.minus(1) ?: return fallback
            val day = rawIsoOrDate.substring(8, 10).toIntOrNull() ?: return fallback
            val monthName = months.getOrNull(monthIdx) ?: return fallback
            val timePart = if (rawIsoOrDate.length >= 16 && rawIsoOrDate.contains("T")) {
                ", " + rawIsoOrDate.substring(11, 16)
            } else {
                ""
            }
            "$day $monthName$timePart"
        } catch (_: Throwable) {
            fallback
        }
    }
}

object WidgetUpdater {
    fun updateAll(context: Context) {
        val appContext = context.applicationContext
        val manager = AppWidgetManager.getInstance(appContext)

        listOf(
            BalanceWidgetProvider::class.java,
            ExpensesWidgetProvider::class.java,
            MarketWidgetProvider::class.java,
            PortfolioWidgetProvider::class.java
        ).forEach { widgetClass ->
            val ids = manager.getAppWidgetIds(ComponentName(appContext, widgetClass))
            if (ids.isNotEmpty()) {
                val intent = Intent(appContext, widgetClass).apply {
                    action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                }
                appContext.sendBroadcast(intent)
            }
        }
    }
}
