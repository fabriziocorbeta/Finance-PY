package py.com.cdco.financespy.widgets

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test
import py.com.cdco.financespy.wallet.PendingCapture
import py.com.cdco.financespy.wallet.TransactionNature
import java.time.ZoneId

class WidgetNotificationCacheUpdaterTest {
    private val pyZone = ZoneId.of("America/Asuncion")

    @Test
    fun prependOptimisticExpenseInsertsAtTopAndPreservesExisting() {
        val existing = JSONArray().apply {
            put(
                JSONObject().apply {
                    put("id", "tx-old")
                    put("name", "Superseis")
                    put("amount_cents", 50000L)
                    put("signed_amount_cents", -50000L)
                    put("currency", "PYG")
                    put("classification", "expense")
                    put("created_at", "2026-11-25T15:00:00Z")
                }
            )
        }.toString()

        val capture = PendingCapture(
            id = "cap-1",
            capturedAt = "2026-11-26T22:15:00Z",
            accountId = "acc-1",
            amount = "150,000",
            merchant = "Petrobras",
            item = "Ueno Mastercard *2601",
            nature = TransactionNature.EXPENSE
        )

        val updatedJson = prependOptimisticExpenseJson(existing, capture, currency = "PYG", zoneId = pyZone)
        assertNotNull(updatedJson)

        val arr = JSONArray(updatedJson!!)
        assertEquals(2, arr.length())
        val first = arr.getJSONObject(0)
        assertEquals("local_cap-1", first.getString("id"))
        assertEquals("Petrobras", first.getString("name"))
        assertEquals(150000L, first.getLong("amount_cents"))
        assertEquals(-150000L, first.getLong("signed_amount_cents"))
        assertEquals("2026-11-26", first.getString("date"))
        assertEquals("tx-old", arr.getJSONObject(1).getString("id"))
    }

    @Test
    fun prependOptimisticIncomeInsertsPositiveAccreditationAtTop() {
        val income = PendingCapture(
            id = "cap-inc",
            capturedAt = "2026-11-27T17:56:36Z",
            accountId = "acc-gnb",
            amount = "1891000",
            merchant = "Pagos",
            item = "Banco GNB Cuenta Nro.***  -001",
            nature = TransactionNature.INCOME
        )

        val updatedJson = prependOptimisticExpenseJson("[]", income, currency = "PYG", zoneId = pyZone)
        assertNotNull(updatedJson)

        val arr = JSONArray(updatedJson!!)
        assertEquals(1, arr.length())
        val first = arr.getJSONObject(0)
        assertEquals("local_cap-inc", first.getString("id"))
        assertEquals("Pagos", first.getString("name"))
        assertEquals("income", first.getString("classification"))
        assertEquals(1891000L, first.getLong("amount_cents"))
        assertEquals(1891000L, first.getLong("signed_amount_cents"))
        assertEquals("2026-11-27", first.getString("date"))
    }

    @Test
    fun removeOptimisticExpenseRemovesMatchingLocalEntry() {
        val capture = PendingCapture(
            id = "cap-dup",
            capturedAt = "2026-11-26T22:15:00Z",
            accountId = "acc-1",
            amount = "25000",
            merchant = "Cafe",
            item = "Tarjeta",
            nature = TransactionNature.EXPENSE
        )

        val withCapture = prependOptimisticExpenseJson("[]", capture, zoneId = pyZone)!!
        val reverted = removeOptimisticExpenseJson(withCapture, "cap-dup")
        assertNotNull(reverted)
        assertEquals(0, JSONArray(reverted!!).length())
    }

    @Test
    fun adjustCurrentBudgetUpdatesSpentRemainingAndPercent() {
        val budget = JSONObject().apply {
            put("budgeted_spending", 1_000_000.0)
            put("actual_spending", 400_000.0)
            put("available_to_spend", 600_000.0)
            put("percent_of_budget_spent", 40.0)
        }.toString()

        val updated = adjustCurrentBudgetJson(budget, 150_000.0)
        assertNotNull(updated)
        val obj = JSONObject(updated!!)
        assertEquals(550_000.0, obj.getDouble("actual_spending"), 0.01)
        assertEquals(450_000.0, obj.getDouble("available_to_spend"), 0.01)
        assertEquals(55.0, obj.getDouble("percent_of_budget_spent"), 0.01)

        val reverted = adjustCurrentBudgetJson(updated, -150_000.0)
        val revertedObj = JSONObject(reverted!!)
        assertEquals(400_000.0, revertedObj.getDouble("actual_spending"), 0.01)
        assertEquals(600_000.0, revertedObj.getDouble("available_to_spend"), 0.01)
    }

    @Test
    fun extractRecentMovementsIncludesIncomeExpensesAndDeduplicatedTransfers() {
        val payload = JSONObject().apply {
            put(
                "transactions",
                JSONArray().apply {
                    put(
                        JSONObject().apply {
                            put("id", "inc-salary")
                            put("classification", "income")
                            put("signed_amount_cents", 1891000L)
                            put("created_at", "2026-11-27T17:56:36Z")
                        }
                    )
                    put(
                        JSONObject().apply {
                            put("id", "internal-transfer-out")
                            put("classification", "expense")
                            put("signed_amount_cents", -96000L)
                            put("created_at", "2026-11-27T18:00:00Z")
                            put(
                                "transfer",
                                JSONObject().apply {
                                    put("id", "tr-1")
                                    put("other_account", JSONObject().put("id", "acc-2").put("name", "Coomecipar"))
                                }
                            )
                        }
                    )
                    put(
                        JSONObject().apply {
                            put("id", "internal-transfer-in")
                            put("classification", "income")
                            put("signed_amount_cents", 96000L)
                            put("created_at", "2026-11-27T18:00:00Z")
                            put(
                                "transfer",
                                JSONObject().apply {
                                    put("id", "tr-1")
                                    put("other_account", JSONObject().put("id", "acc-1").put("name", "Continental"))
                                }
                            )
                        }
                    )
                    put(
                        JSONObject().apply {
                            put("id", "exp-older")
                            put("classification", "expense")
                            put("signed_amount_cents", -10000L)
                            put("created_at", "2026-11-26T10:00:00Z")
                        }
                    )
                }
            )
        }.toString()

        val extracted = extractRecentExpensesFromApiResponse(payload)
        assertNotNull(extracted)
        val arr = JSONArray(extracted!!)
        assertEquals(3, arr.length())
        assertEquals("internal-transfer-out", arr.getJSONObject(0).getString("id"))
        assertEquals("inc-salary", arr.getJSONObject(1).getString("id"))
        assertEquals("exp-older", arr.getJSONObject(2).getString("id"))
    }

    @Test
    fun formatShortDateLabelConvertsUtcInstantToLocalTimeZone() {
        // 2026-11-26T22:15:00Z in America/Asuncion (UTC-3 in November) is 26 Nov, 19:15
        val label = WidgetDataLoader.formatShortDateLabel(
            rawIsoOrDate = "2026-11-26T22:15:00Z",
            fallback = "Período",
            zoneId = pyZone
        )
        assertEquals("26 Nov, 19:15", label)
    }
}
