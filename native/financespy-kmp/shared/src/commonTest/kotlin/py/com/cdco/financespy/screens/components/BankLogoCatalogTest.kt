package py.com.cdco.financespy.screens.components

import py.com.cdco.financespy.db.AccountEntity
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class BankLogoCatalogTest {

    @Test
    fun matchesParaguayanBanksAndSpecificBrandsBeforeShorterOnes() {
        assertEquals("itau_py", BankLogoCatalog.match(name = "Banco ITAU")?.code)
        assertEquals("ueno", BankLogoCatalog.match(name = "Ueno Bank")?.code)
        assertEquals("continental", BankLogoCatalog.match(name = "Banco Continental")?.code)
        assertEquals("coomecipar", BankLogoCatalog.match(name = "Coomecipar LTDA")?.code)
        assertEquals("basa_capital", BankLogoCatalog.match(name = "Basa Capital")?.code)
        assertEquals("basa", BankLogoCatalog.match(name = "Banco Basa")?.code)
        assertEquals("takenos", BankLogoCatalog.match(name = "Takenos")?.code)
        assertEquals("gnb", BankLogoCatalog.match(institutionDomain = "bancognb.com.py", name = "Mi Cuenta")?.code)
        assertNull(BankLogoCatalog.match(name = "Efectivo"))
    }

    @Test
    fun resolvesLinkedBankLogoForScheduledSavings() {
        val bank = AccountEntity(
            id = "bank-1",
            name = "ueno bank",
            balanceCents = 1_500_000L,
            cashBalanceCents = 1_500_000L,
            currency = "PYG",
            classification = "asset",
            accountType = "depository",
            subtype = null,
            status = "active",
            updatedAt = "2026-12-05T00:00:00Z",
            institutionName = "ueno bank"
        )
        val ahorroProgramado = AccountEntity(
            id = "sav-1",
            name = "Ahorro Programado",
            balanceCents = 500_000L,
            cashBalanceCents = 500_000L,
            currency = "PYG",
            classification = "asset",
            accountType = "investment",
            subtype = "scheduled_savings",
            status = "active",
            updatedAt = "2026-12-05T00:00:00Z",
            linkedAccountId = "bank-1",
            isScheduledSavings = true
        )

        val resolved = BankLogoCatalog.resolveForAccount(
            account = ahorroProgramado,
            accountsById = mapOf(bank.id to bank, ahorroProgramado.id to ahorroProgramado)
        )
        assertEquals("ueno", resolved?.code)
    }
}
