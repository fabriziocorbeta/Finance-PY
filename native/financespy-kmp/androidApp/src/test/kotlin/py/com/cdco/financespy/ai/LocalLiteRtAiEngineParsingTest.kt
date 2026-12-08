package py.com.cdco.financespy.ai

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertThrows
import org.junit.Test
import py.com.cdco.financespy.api.dto.AccountDto
import py.com.cdco.financespy.api.dto.CategoryDto
import py.com.cdco.financespy.api.dto.MerchantDto

class LocalLiteRtAiEngineParsingTest {

    private val accounts = listOf(
        AccountDto(
            id = "acc-bank",
            name = "Banco ITAU",
            balance_cents = 1_000_000L,
            cash_balance_cents = 1_000_000L,
            currency = "PYG",
            classification = "asset",
            account_type = "checking",
            status = "active",
            updated_at = "2026-12-08"
        ),
        AccountDto(
            id = "acc-cash",
            name = "Efectivo (PYG)",
            balance_cents = 500_000L,
            cash_balance_cents = 500_000L,
            currency = "PYG",
            classification = "asset",
            account_type = "cash",
            status = "active",
            updated_at = "2026-12-08"
        ),
        AccountDto(
            id = "acc-card",
            name = "Visa Classic",
            balance_cents = 0L,
            cash_balance_cents = 0L,
            currency = "PYG",
            classification = "liability",
            account_type = "credit_card",
            status = "active",
            updated_at = "2026-12-08"
        ),
        AccountDto(
            id = "acc-usd",
            name = "Ahorro USD",
            balance_cents = 10_000L,
            cash_balance_cents = 10_000L,
            currency = "USD",
            classification = "asset",
            account_type = "savings",
            status = "active",
            updated_at = "2026-12-08"
        )
    )

    private val categories = listOf(
        CategoryDto(id = "cat-snack", name = "Meriendas - Schatzi", color = "#EC4899", icon = "coffee"),
        CategoryDto(id = "cat-transport", name = "Transporte", color = "#3B82F6", icon = "car"),
        CategoryDto(id = "cat-food", name = "Comida", color = "#F97316", icon = "utensils")
    )

    private val merchants = listOf(
        MerchantDto(
            id = "merch-oveja",
            name = "Oveja Negra Luque",
            commercial_name = "Oveja Negra",
            legal_name = "OVEJA NEGRA S.R.L.",
            tax_id = "80057772-8",
            type = "FamilyMerchant"
        )
    )

    @Test
    fun parsesParaguayanInvoiceWithLineItemsAndMatchesMerchantAccountCategory() {
        val raw = """
            {
              "merchant": "Oveja Negra",
              "legal_name": "OVEJA NEGRA S.R.L.",
              "commercial_name": "Oveja Negra Luque",
              "date": "06/12/2026",
              "amount": "25.000",
              "currency": "Gs.",
              "invoice_number": "006-001-0005387",
              "tax_id": "80057772-8",
              "payment_method": "CONTADO",
              "direction": "expense",
              "category_name": "Meriendas - Schatzi",
              "line_items": [
                { "description": "PASTAROLA MEDIALUNA SIMPLE", "quantity": 1, "unit_price": "15.000", "total": "15.000" },
                { "description": "CAFÉ AMERICANO", "quantity": 1, "total": "10.000" }
              ]
            }
        """.trimIndent()

        val res = LocalAiResponseParser.buildInvoiceResponse(raw, accounts, categories, merchants, todayIso = "2026-12-08")

        assertEquals("PYG", res.suggestion.currency)
        assertEquals(25000.0, res.suggestion.amount!!, 0.01)
        assertEquals(25000L, res.suggestion.amount_cents)
        assertEquals("2026-12-06", res.suggestion.date)
        assertEquals("merch-oveja", res.suggestion.suggested_merchant?.id)
        assertEquals("acc-cash", res.suggestion.suggested_account?.id)
        assertEquals("cat-snack", res.suggestion.suggested_category?.id)
        assertEquals(2, res.suggestion.line_items.size)
        assertEquals(10000.0, res.suggestion.line_items[1].unit_price!!, 0.01)
        assertEquals("Factura 006-001-0005387 · RUC 80057772-8", res.suggestion.notes)
    }

    @Test
    fun pygDecimalFloatDoesNotMultiplyByTen() {
        val raw = """
            {"merchant":"Biggie","amount":25000.0,"currency":"PYG","line_items":[{"description":"Pan","quantity":1,"unit_price":"25000.00","total":25000.0}]}
        """.trimIndent()

        val res = LocalAiResponseParser.buildInvoiceResponse(raw, accounts, categories, merchants, todayIso = "2026-12-08")

        assertEquals(25000.0, res.suggestion.amount!!, 0.01)
        assertEquals(25000L, res.suggestion.amount_cents)
        assertEquals(25000.0, res.suggestion.line_items.first().unit_price!!, 0.01)
    }

    @Test
    fun stripsThinkBlockAndMarkdownFences() {
        val raw = """
            <think>El total a pagar es 42.000 Gs.</think>
            ```json
            {"merchant":"Superseis","amount":42000,"currency":"PYG","date":"2026-12-08","payment_method":"card"}
            ```
        """.trimIndent()

        val res = LocalAiResponseParser.buildInvoiceResponse(raw, accounts, categories, merchants, todayIso = "2026-12-08")

        assertEquals("Superseis", res.suggestion.name)
        assertEquals(42000.0, res.suggestion.amount!!, 0.01)
        assertEquals("acc-card", res.suggestion.suggested_account?.id)
    }

    @Test
    fun recoversTruncatedJsonOutput() {
        val raw = """
            {"merchant":"Farmacenter","tax_id":"80011223-4","invoice_number":"001-001-0009999","amount":85000,"currency":"PYG","line_items":[{"description":"Vitamina
        """.trimIndent()

        val res = LocalAiResponseParser.buildInvoiceResponse(raw, accounts, categories, merchants, todayIso = "2026-12-08")

        assertEquals("Farmacenter", res.suggestion.name)
        assertEquals(85000.0, res.suggestion.amount!!, 0.01)
        assertEquals("80011223-4", res.invoice.tax_id)
    }

    @Test
    fun throwsWhenNeitherMerchantNorAmountCanBeExtracted() {
        assertThrows(IllegalStateException::class.java) {
            LocalAiResponseParser.buildInvoiceResponse("""{"summary":"borroso"}""", accounts, categories, merchants)
        }
    }

    @Test
    fun parsesMultipleTransactionsFromTextAndMatchesCategories() {
        val raw = """
            {"items":[
              {"name":"Almuerzo","merchant":"Almuerzo","amount":25000,"currency":"PYG","direction":"expense","category_name":"Comida"},
              {"name":"Uber","merchant":"Uber","amount":"12.000","currency":"PYG","direction":"expense","payment_method":"card"}
            ]}
        """.trimIndent()

        val res = LocalAiResponseParser.buildTextResponse(raw, "PYG", accounts, categories, merchants, todayIso = "2026-12-08")

        assertEquals(2, res.count)
        assertEquals(25000.0, res.items[0].amount!!, 0.01)
        assertEquals("cat-food", res.items[0].suggested_category?.id)
        assertEquals(12000.0, res.items[1].amount!!, 0.01)
        assertEquals("cat-transport", res.items[1].suggested_category?.id)
        assertEquals("acc-card", res.items[1].suggested_account?.id)
    }

    @Test
    fun parsesUsdCommaAndDotDecimalsCorrectly() {
        val raw = """{"merchant":"Amazon","amount":"1,234.56","currency":"US$"}"""

        val res = LocalAiResponseParser.buildInvoiceResponse(raw, accounts, categories, merchants, todayIso = "2026-12-08")

        assertEquals("USD", res.suggestion.currency)
        assertEquals(1234.56, res.suggestion.amount!!, 0.001)
        assertEquals(123456L, res.suggestion.amount_cents)
        assertNotNull(res.suggestion.suggested_account)
        assertEquals("acc-usd", res.suggestion.suggested_account?.id)
    }
}
