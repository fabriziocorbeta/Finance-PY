package py.com.cdco.financespy.wallet

import org.junit.Assert.assertEquals
import org.junit.Test

class PurchaseExtractorTest {
    @Test
    fun testWalletTapExtractor() {
        val extractor = WalletTapExtractor

        // original case
        var purchases = extractor.extract("Super6", "PYG150,000 con MiTarjeta")
        assertEquals(1, purchases.size)
        assertEquals("150000", purchases[0].amount) // Note: Amount is now clean of commas
        assertEquals("MiTarjeta", purchases[0].cardText)
        assertEquals("Super6", purchases[0].merchant)

        // new case 1: with dot
        purchases = extractor.extract("Super6", "PYG 150.000 con MiTarjeta")
        assertEquals(1, purchases.size)
        assertEquals("150000", purchases[0].amount)
        assertEquals("MiTarjeta", purchases[0].cardText)
        assertEquals("Super6", purchases[0].merchant)

        // new case 2: no separator, space
        purchases = extractor.extract("Super6", "PYG 150000 con MiTarjeta")
        assertEquals(1, purchases.size)
        assertEquals("150000", purchases[0].amount)

        // new case 3: Gs. / ₲ / English "with"
        purchases = extractor.extract("Biggie", "Gs. 45.000 con Amex ••2269")
        assertEquals(1, purchases.size)
        assertEquals("45000", purchases[0].amount)
        assertEquals("Amex ••2269", purchases[0].cardText)

        purchases = extractor.extract("Biggie", "₲45.000 with Amex ••2269")
        assertEquals(1, purchases.size)
        assertEquals("45000", purchases[0].amount)
        assertEquals("Amex ••2269", purchases[0].cardText)
    }

    @Test
    fun testGnbSmsExtractor() {
        val extractor = GnbSmsExtractor

        // Income case
        val text = "Banco GNB le informa que se registro un Credito en su Cuenta Nro.***  -001: Gs. 930.000 en concepto de Pagos 14/10/2026 19:05:55"
        val purchases = extractor.extract("Banco GNB", text)
        assertEquals(1, purchases.size)
        assertEquals("930000", purchases[0].amount)
        assertEquals("Banco GNB Cuenta Nro.***  -001", purchases[0].cardText)
        assertEquals("Pagos", purchases[0].merchant)
        assertEquals(TransactionNature.INCOME, purchases[0].nature)

        // Real outgoing transfer debit SMS (sender 5024620)
        val debitText = "Estimado cliente: Banco GNB le informa que se registró un débito de Gs. 885.000 en su cuenta Nro.***23-001 en concepto de Transferencia interbancaria enviada. 14/11 19:12:32"
        val debitPurchases = extractor.extract("5024620", debitText)
        assertEquals(1, debitPurchases.size)
        assertEquals("885000", debitPurchases[0].amount)
        assertEquals("Banco GNB cuenta Nro.***23-001", debitPurchases[0].cardText)
        assertEquals("Transferencia interbancaria enviada", debitPurchases[0].merchant)
        assertEquals(TransactionNature.EXPENSE, debitPurchases[0].nature)
        assertEquals(true, debitPurchases[0].preferDepository)

        // Synthetic malformed line should still not match
        val nonMatchText = "Banco GNB le informa que se registro un Debito en su Cuenta Nro.***  -001: Gs. 930.000 en concepto de Pagos 14/10/2026 19:05:55"
        val emptyPurchases = extractor.extract("Banco GNB", nonMatchText)
        assertEquals(0, emptyPurchases.size)
    }

    @Test
    fun testItauSmsExtractor() {
        val extractor = ItauSmsExtractor

        // Debit
        var purchases = extractor.extract(
            title = "Itau informa",
            text = "Itau informa: Registramos un debito en tu Cuenta ****2858 de Gs.*****49.300 por FCIA PUNTO FARMA P 737 al 15/10/2026 14:50:17"
        )

        assertEquals(1, purchases.size)
        assertEquals("49300", purchases[0].amount)
        assertEquals("Itau", purchases[0].cardText)
        assertEquals("FCIA PUNTO FARMA P 737", purchases[0].merchant)

        // Balance (should be ignored)
        purchases = extractor.extract(
            title = "Itau informa",
            text = "Itau informa: El saldo de su Cta.de Ahorro 520412858 es de *****145.000 Gs. al 15/10/2026 15:00:00"
        )
        assertEquals(0, purchases.size)
    }

    @Test
    fun testContinentalCashbackExtractor() {
        val extractor = ContinentalCashbackExtractor

        // Real cashback confirmation push (not an SMS -- from the Contiapp itself)
        var purchases = extractor.extract(
            title = "Banco Continental",
            text = "Ahorraste Gs. 155.275 en CONTIMARKET CHECKOUT. Seguí sumando reintegros con tu tarjeta Continental."
        )
        assertEquals(1, purchases.size)
        assertEquals("155275", purchases[0].amount)
        assertEquals("Banco Continental", purchases[0].cardText)
        assertEquals("CONTIMARKET CHECKOUT", purchases[0].merchant)
        assertEquals(TransactionNature.INCOME, purchases[0].nature)

        // Other real Contiapp pushes seen in the wild -- none carry a Gs.
        // amount, must not match.
        val nonMatches = listOf(
            "Informamos que hoy, 16/10, de 22:00h a 01:00h, se podrían presentar intermitencias en los pagos de servicios a través de la app Contimóvil y web debido a trabajos de mantenimiento programados. Agradecemos su comprensión.",
            "La seguridad empieza contigo. Protegé tus datos y nunca compartas información de tarjetas, pines o códigos. Ante dudas, llamanos al 021 419 3000.",
            "¡Retirá tu tarjeta al instante en Nissei España! Te esperamos hoy, 15 de octubre, hasta las 19h.",
            "Pide tu tarjeta internacional. Haz tus compras en todo el mundo al mejor tipo de cambio"
        )
        nonMatches.forEach { text ->
            assertEquals(0, extractor.extract("Banco Continental", text).size)
        }
    }

    @Test
    fun testContinentalTransferExtractor() {
        val extractor = ContinentalTransferExtractor

        val realNotification = """
            Razon de comunicacion: Transferencia acreditada en cuenta
            Fecha y hora de Operacion: 25/11/2026 14:22:11
            Entidad Pagadora: BNF
            Nro. de Cuenta del Pagador: 000-15-0415176
            Moneda y Monto: PYG. 438.000
            Comentario del cliente: SIN COMENTARIO
        """.trimIndent()

        var purchases = extractor.extract("Banco Continental", realNotification)
        assertEquals(1, purchases.size)
        assertEquals("438000", purchases[0].amount)
        assertEquals("Banco Continental", purchases[0].cardText)
        assertEquals("Transferencia BNF", purchases[0].merchant)
        assertEquals(TransactionNature.INCOME, purchases[0].nature)

        val withComment = """
            Razon de comunicacion: Transferencia acreditada en cuenta
            Fecha y hora de Operacion: 25/11/2026 15:00:00
            Entidad Pagadora: ITAU
            Nro. de Cuenta del Pagador: 000-12-3456789
            Moneda y Monto: PYG. 1.250.000
            Comentario del cliente: Pago factura noviembre
        """.trimIndent()

        purchases = extractor.extract("Banco Continental", withComment)
        assertEquals(1, purchases.size)
        assertEquals("1250000", purchases[0].amount)
        assertEquals("Banco Continental", purchases[0].cardText)
        assertEquals("Transferencia ITAU - Pago factura noviembre", purchases[0].merchant)
        assertEquals(TransactionNature.INCOME, purchases[0].nature)

        val outgoingMultiline = """
            Razon de comunicacion: La transferencia ha sido enviada
            Nro. de Operacion: 944368
            Fecha y hora de Operacion: 30/11/2026 11:18:30
            Cliente Pagador: FABRIZIO ALEJANDRO CORBETA DOMINGUEZ
            Nro. de Cuenta del Pagador: 01-00334616-09
            Moneda y Monto: PYG. 438.000
            Entidad Beneficiaria: COOPERATIVA COOMECIPAR LTDA
            Cliente Beneficiario: FABRIZIO ALEJANDRO CORBETA DOMINGUEZ
            Nro. de Cuenta del Beneficiario: 1311310017
        """.trimIndent()

        purchases = extractor.extract("Banco Continental", outgoingMultiline)
        assertEquals(1, purchases.size)
        assertEquals("438000", purchases[0].amount)
        assertEquals("Banco Continental", purchases[0].cardText)
        assertEquals("Transferencia a COOPERATIVA COOMECIPAR LTDA", purchases[0].merchant)
        assertEquals(TransactionNature.EXPENSE, purchases[0].nature)
        assertEquals(true, purchases[0].preferDepository)

        // Contiapp also posts a single-line Notifee variant 15ms apart; field
        // boundaries must produce the exact same Purchase without bleeding
        // "Cliente Beneficiario..." into the beneficiary entity name.
        val outgoingSingleLine = "Razon de comunicacion: La transferencia ha sido enviada Nro. de Operacion: 944368 Fecha y hora de Operacion: 30/11/2026 11:18:30 Cliente Pagador: FABRIZIO ALEJANDRO CORBETA DOMINGUEZ Nro. de Cuenta del Pagador: 01-00334616-09 Moneda y Monto: PYG. 438.000 Entidad Beneficiaria: COOPERATIVA COOMECIPAR LTDA Cliente Beneficiario: FABRIZIO ALEJANDRO CORBETA DOMINGUEZ Nro. de Cuenta del Beneficiario: 1311310017"

        assertEquals(purchases, extractor.extract("Banco Continental", outgoingSingleLine))

        val promo = "Los miércoles, la lista del súper viene con algo más: beneficios para vos."
        assertEquals(0, extractor.extract("Banco Continental", promo).size)
    }

    @Test
    fun testCoomeciparExtractor() {
        val extractor = CoomeciparExtractor

        // Real incoming transfers from py.coop.coomercipar.institucional
        val fromConti = "Coomecipar informa: Ha recibido una transferencia de BANCO CONTINENTAL S.A.E.C.A.,a su caja de ahorros nro. 11-131131-001-7 de Gs. 438.000. 30-11-2026 11:18:43"
        val fromItau = "Coomecipar informa: Ha recibido una transferencia de ITAU S.A.,a su caja de ahorros nro. 11-131131-001-7 de Gs. 223.273. 30-11-2026 11:19:33"

        val bundled = extractor.extract("Serviweb Coomecipar", "$fromItau\n$fromConti")
        assertEquals(2, bundled.size)
        assertEquals("223273", bundled[0].amount)
        assertEquals("Coomecipar LTDA", bundled[0].cardText)
        assertEquals("Transferencia ITAU S.A.", bundled[0].merchant)
        assertEquals(TransactionNature.INCOME, bundled[0].nature)
        assertEquals(true, bundled[0].preferDepository)

        assertEquals("438000", bundled[1].amount)
        assertEquals("Coomecipar LTDA", bundled[1].cardText)
        assertEquals("Transferencia BANCO CONTINENTAL S.A.E.C.A.", bundled[1].merchant)
        assertEquals(TransactionNature.INCOME, bundled[1].nature)

        // Real Serviweb debit SMS (shortcode 88177)
        val serviwebDebit = "Coomecipar informa: Se ha debitado de su caja de ahorros nro. 11-131131-001-7 el monto de Gs. 660.000, a traves de la Serviweb.30-11-2026 13:42:25"
        val debits = extractor.extract("88177", serviwebDebit)
        assertEquals(1, debits.size)
        assertEquals("660000", debits[0].amount)
        assertEquals("Coomecipar LTDA", debits[0].cardText)
        assertEquals("Débito a traves de la Serviweb", debits[0].merchant)
        assertEquals(TransactionNature.EXPENSE, debits[0].nature)
        assertEquals(true, debits[0].preferDepository)

        // Real promotional push must not match
        val promo = "¡Regalamos 2 Hyundai Creta 0km y muchos premios más! Desembolsá créditos desde G 10.000.000 y participá del sorteo. Condiciones en www.coomecipar.coop.py"
        assertEquals(0, extractor.extract("", promo).size)

        assertEquals(
            listOf(CoomeciparExtractor),
            BankNotificationExtractors.forPackage("py.coop.coomercipar.institucional")
        )
    }

    @Test
    fun testBankNotificationExtractorsWatchesContiapp() {
        assertEquals(
            listOf(ContinentalCashbackExtractor, ContinentalTransferExtractor),
            BankNotificationExtractors.forPackage("py.com.bancontinental.contiapp")
        )
    }

    @Test
    fun testSamsungMessagingMatchesGoogleMessagingExtractors() {
        val googleExtractors = BankNotificationExtractors.forPackage("com.google.android.apps.messaging")
        val samsungExtractors = BankNotificationExtractors.forPackage("com.samsung.android.messaging")

        assertEquals(googleExtractors, samsungExtractors)
        assertEquals(4, samsungExtractors.size)
    }

    @Test
    fun testBasaCapitalExtractor() {
        val extractor = BasaCapitalExtractor

        val purchases = extractor.extract(
            title = "Fabrizio Alejandro tu rescate ha sido aprobado",
            text = "✅ Tu rescate de 223.573 PYG de Fondo Mutuo Vista Guaraníes, se encuentra aprobado, en minutos se acreditara a tu cuenta seleccionada. Seguimos cuidando tu inversión."
        )

        assertEquals(1, purchases.size)
        assertEquals("223573", purchases[0].amount)
        assertEquals("Basa Capital Fondo Mutuo Vista Guaraníes", purchases[0].cardText)
        assertEquals("Rescate Fondo Mutuo Vista Guaraníes", purchases[0].merchant)
        assertEquals(TransactionNature.EXPENSE, purchases[0].nature)

        // Pending or rejected notifications must not be captured
        val pending = extractor.extract(
            title = "Solicitud de rescate recibida",
            text = "Tu rescate de 223.573 PYG de Fondo Mutuo Vista Guaraníes, se encuentra en proceso."
        )
        assertEquals(0, pending.size)

        assertEquals(
            listOf(BasaCapitalExtractor),
            BankNotificationExtractors.forPackage("com.basa_capital.basa_capital")
        )
    }
}
