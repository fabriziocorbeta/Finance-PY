package py.com.cdco.financespy.wallet

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AccountCandidatesTest {
    @Test
    fun snapshotRoundTripKeepsEveryField() {
        val original = listOf(
            CardTextMatcher.Candidate("a1", "Banco GNB", null, "Banco GNB", "depository"),
            CardTextMatcher.Candidate("a2", "Mastercard - Conti", "8394", "Banco Continental", "credit_card")
        )

        assertEquals(original, parseCandidatesJson(candidatesToJson(original)))
    }

    @Test
    fun corruptSnapshotParsesAsEmptyInsteadOfThrowing() {
        assertTrue(parseCandidatesJson("not json").isEmpty())
    }

    @Test
    fun parsesServerAccountsPageWithNullableFields() {
        val json = """
            {"accounts":[
              {"id":"x1","name":"Banco GNB","account_type":"depository","card_identifier":null,"institution_name":"Banco GNB"},
              {"id":"x2","name":"Amex","account_type":"credit_card","card_identifier":"2269","institution_name":null}
            ],"pagination":{"page":1,"per_page":100,"total_count":2,"total_pages":3}}
        """.trimIndent()

        val (items, totalPages) = parseAccountsPage(json)

        assertEquals(3, totalPages)
        assertEquals(2, items.size)
        assertNull(items[0].cardIdentifier)
        assertEquals("Banco GNB", items[0].institutionName)
        assertEquals("2269", items[1].cardIdentifier)
        assertNull(items[1].institutionName)
    }

    @Test
    fun gnbSalarySmsResolvesWhenAccountHasInstitution() {
        val sms = "Banco GNB le informa que se registro un Credito en su Cuenta Nro.***  -001: " +
            "Gs. 930.000 en concepto de Pagos 11/12/2026 15:58:08"
        val purchase = GnbSmsExtractor.extract("", sms).single()
        val accounts = listOf(
            CardTextMatcher.Candidate("gnb", "Banco GNB", null, "Banco GNB", "depository"),
            CardTextMatcher.Candidate("conti", "Mastercard - Conti", "8394", "Banco Continental", "credit_card")
        )

        assertEquals("930000", purchase.amount)
        assertEquals(TransactionNature.INCOME, purchase.nature)
        assertEquals(
            CardTextMatcher.Result.Matched("gnb", CardTextMatcher.Strategy.INSTITUTION),
            CardTextMatcher.match(purchase.cardText, accounts)
        )
    }
}
