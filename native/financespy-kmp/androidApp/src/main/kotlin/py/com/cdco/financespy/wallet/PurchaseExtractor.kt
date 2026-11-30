package py.com.cdco.financespy.wallet

enum class TransactionNature { INCOME, EXPENSE }

data class Purchase(
    val amount: String,
    val cardText: String,
    val merchant: String,
    val nature: TransactionNature = TransactionNature.EXPENSE,
    val preferDepository: Boolean = nature == TransactionNature.INCOME
)

interface BankNotificationExtractor {
    // Returns every purchase found in one notification, not just the first.
    // See ContinentalSmsExtractor: grouped/delayed SMS notifications can
    // carry more than one transaction in a single post.
    fun extract(title: String, text: String): List<Purchase>
}

// Google Wallet NFC tap-to-pay. Notification title IS the merchant name
// here (Wallet doesn't echo it in the body), text is "PYG<amount> con
// <card>". Amount comes comma-grouped ("150,000") -- WebhookClient already
// strips commas before posting, so left as-is.
object WalletTapExtractor : BankNotificationExtractor {
    private val PATTERN = Regex(
        """(?:PYG|Gs\.?|₲)\s*([\d,.]+)\s+(?:con|with)\s+(.+)""",
        RegexOption.IGNORE_CASE
    )

    override fun extract(title: String, text: String): List<Purchase> {
        val match = PATTERN.find(text) ?: return emptyList()
        val (amount, cardText) = match.destructured
        return listOf(Purchase(amount.replace(",", "").replace(".", ""), cardText.trim(), merchant = title))
    }
}

// ueno bank (py.com.elcomercio.retailbanking). Real notification pair:
//   title: "Pagaste en GOOGLE *YouTube        LONDON        GBR"
//   text:  "Usaste tu tarjeta Mastercard *2601 para pagar Gs. 62.527 el dia 08-10-2026 22:34:15"
// Only "Pagaste en ..." notifications are purchases; reintegro/cashback ones
// ("¡Te reintegramos Gs. X!") don't match TITLE_PATTERN and are correctly
// skipped -- they're not an expense, counting them would double them up
// against the purchase that earned the cashback.
object UenoBankExtractor : BankNotificationExtractor {
    private val TITLE_PATTERN = Regex("""^Pagaste en\s+(.+)$""")
    private val TEXT_PATTERN = Regex("""Usaste tu tarjeta (.+?) para pagar Gs\.\s*([\d.]+)""")

    override fun extract(title: String, text: String): List<Purchase> {
        val merchantMatch = TITLE_PATTERN.find(title.trim()) ?: return emptyList()
        val textMatch = TEXT_PATTERN.find(text) ?: return emptyList()
        val (cardText, rawAmount) = textMatch.destructured
        val merchant = merchantMatch.groupValues[1].trim().replace(Regex("\\s{2,}"), " ")
        // Gs. amounts use '.' as the thousands separator, not a decimal
        // point ("62.527" is 62,527 Gs, not 62.527) -- strip it so the
        // backend's BigDecimal parse doesn't read it as fractional Guaraníes.
        //
        // ueno's own notification text never says "Ueno" -- it's just
        // "Mastercard *2601" -- but AccountMapping keys off brand substrings
        // ("Ueno", "CLASICA", ...), so prefix it here or this card would
        // never match and every ueno purchase would be silently dropped as
        // "unrecognized_card".
        return listOf(Purchase(rawAmount.replace(".", ""), "Ueno ${cardText.trim()}", merchant))
    }
}

// Banco Continental does NOT push these through its own app
// (py.com.bancontinental.contiapp) -- that app only sends marketing/cashback
// notifications. Real transaction alerts arrive as plain SMS, delivered
// through the phone's default messaging app (confirmed live: sender
// shortcode "26684", via com.google.android.apps.messaging). Real text:
//   "Banco Continental S.A.E.C.A.. informa. TRANS. APROBADA de la tarjeta
//    DINELCO CLASICA 2744 , monto: 301.500-, en: CONTIMARKET CHECKOUT."
// The SMS app's notification is shared by every sender, and when several
// transaction SMS arrive while notifications are grouped (phone locked,
// Do Not Disturb, multiple purchases in quick succession), Android bundles
// them into ONE notification whose body is multiple "TRANS. APROBADA..."
// messages concatenated -- confirmed live (two real fuel purchases arrived
// bundled in a single notification). findAll (not find) extracts every one
// of them instead of just the first; a '.' only followed by whitespace-or-
// end (not just end-of-string) closes the merchant capture so it doesn't
// run on into the next bundled message.
object ContinentalSmsExtractor : BankNotificationExtractor {
    private val PATTERN = Regex(
        """TRANS\.\s*APROBADA de la tarjeta\s+(.+?)\s*,\s*monto:\s*([\d.]+)-?\s*,\s*en:\s*(.+?)\.(?=\s|$)"""
    )

    override fun extract(title: String, text: String): List<Purchase> {
        return PATTERN.findAll(text).map { match ->
            val (cardText, rawAmount, merchant) = match.destructured
            Purchase(rawAmount.replace(".", ""), cardText.trim(), merchant.trim())
        }.toList()
    }
}


// Banco GNB sends real transaction alerts as plain SMS, delivered
// through the phone's default messaging app.
// Real text for income:
//   "Banco GNB le informa que se registro un Credito en su Cuenta Nro.***  -001: Gs. 930.000 en concepto de Pagos 14/10/2026 19:05:55"
// Real text for outgoing transfer / account debit (sender 5024620):
//   "Estimado cliente: Banco GNB le informa que se registró un débito de Gs. 885.000 en su cuenta Nro.***23-001 en concepto de Transferencia interbancaria enviada. 14/11 19:12:32"
object GnbSmsExtractor : BankNotificationExtractor {
    private val CREDITO_PATTERN = Regex(
        """Credito en su (Cuenta Nro\..*?):\s*[Gg]s\.\s*([\d.]+)\s*en concepto de\s+(.+?)\s+\d{2}/\d{2}/\d{4}"""
    )
    private val DEBITO_PATTERN = Regex(
        """se registr[oó] un d[eé]bito de\s*[Gg]s\.\s*([\d.]+)\s+en su (cuenta Nro\..*?)\s+en concepto de\s+(.+?)\.?\s+\d{2}/\d{2}(?:/\d{4})?\s+\d{2}:\d{2}""",
        RegexOption.IGNORE_CASE
    )

    override fun extract(title: String, text: String): List<Purchase> {
        val credits = CREDITO_PATTERN.findAll(text).map { match ->
            val (accountFragment, rawAmount, merchant) = match.destructured
            // GNB's own SMS text never says "GNB" near the account identifier
            // (it's just "Cuenta Nro.*** -001") -- but AccountMapping keys off
            // brand substrings, same reasoning as UenoBankExtractor above, so
            // prefix it here or this would always be dropped as
            // "unrecognized_card".
            //
            // The prefix must be the FULL real account name ("Banco GNB"),
            // not a bare "GNB": this family has three GNB-ish accounts
            // ("Banco GNB", a stale unused "GNB", and "MasterCard - GNB"),
            // and CardTextMatcher disambiguates depository vs credit_card when
            // preferDepository is true.
            Purchase(
                amount = rawAmount.replace(".", ""),
                cardText = "Banco GNB ${accountFragment.trim()}",
                merchant = merchant.trim(),
                nature = TransactionNature.INCOME,
                preferDepository = true
            )
        }

        val debits = DEBITO_PATTERN.findAll(text).map { match ->
            val (rawAmount, accountFragment, concept) = match.destructured
            Purchase(
                amount = rawAmount.replace(".", ""),
                cardText = "Banco GNB ${accountFragment.trim()}",
                merchant = concept.trim(),
                nature = TransactionNature.EXPENSE,
                preferDepository = true
            )
        }

        return (credits + debits).toList()
    }
}

object ItauSmsExtractor : BankNotificationExtractor {
    private val PATTERN = Regex(
        """Registramos un debito en tu Cuenta\s+\*+(\d+)\s+de\s+Gs\.\*+([\d.]+)\s+por\s+(.+?)\s+al\s+\d{2}/\d{2}/\d{4}"""
    )

    override fun extract(title: String, text: String): List<Purchase> {
        return PATTERN.findAll(text).map { match ->
            val (_, rawAmount, merchant) = match.destructured
            // Use "Itau" as the cardText since we match "Banco ITAU" with substring.
            Purchase(
                amount = rawAmount.replace(".", ""),
                cardText = "Itau",
                merchant = merchant.trim(),
                nature = TransactionNature.EXPENSE,
                preferDepository = true
            )
        }.toList()
    }
}

// Unlike real Continental transaction alerts (SMS, see ContinentalSmsExtractor's
// own comment on why), the Contiapp itself (py.com.bancontinental.contiapp) was
// confirmed in a prior session to push ONLY marketing/cashback notifications --
// no real transaction data -- which is why that package was never added to
// BY_PACKAGE. That was too broad a conclusion: the specific "reintegro"
// confirmation push ("Ahorraste Gs. 155.275 en CONTIMARKET CHECKOUT. Seguí
// sumando reintegros con tu tarjeta Continental.") DOES carry a real amount --
// it's Continental crediting cashback back to the user, a real income event,
// not an ad. Every other Contiapp push seen in the wild (maintenance notices,
// security tips, "pedí tu tarjeta internacional", card-pickup reminders) has
// no Gs. amount at all, so this pattern can't accidentally match them.
object ContinentalCashbackExtractor : BankNotificationExtractor {
    private val PATTERN = Regex(
        """Ahorraste\s+Gs\.\s*([\d.]+)\s+en\s+(.+?)\.\s*Segu[ií]"""
    )

    override fun extract(title: String, text: String): List<Purchase> {
        return PATTERN.findAll(text).map { match ->
            val (rawAmount, merchant) = match.destructured
            // "Banco Continental" is the only real account this can
            // unambiguously match (AccountMapping does a bidirectional
            // substring check against AccountDao.observeAll()) -- there's
            // no account-number fragment in this notification to append,
            // unlike GnbSmsExtractor, so the plain account name is enough.
            Purchase(
                amount = rawAmount.replace(".", ""),
                cardText = "Banco Continental",
                merchant = merchant.trim(),
                nature = TransactionNature.INCOME
            )
        }.toList()
    }
}

// Banco Continental bank transfer pushes from Contiapp
// (py.com.bancontinental.contiapp), both incoming and outgoing.
// Real incoming notification observed live:
//   "Razon de comunicacion: Transferencia acreditada en cuenta
//    Fecha y hora de Operacion: 25/11/2026 14:22:11
//    Entidad Pagadora: BNF
//    Nro. de Cuenta del Pagador: 000-15-0415176
//    Moneda y Monto: PYG. 438.000
//    Comentario del cliente: SIN COMENTARIO"
// Real outgoing notification observed live (Contiapp posts BOTH a multiline
// FCM BigText notification and a single-line Notifee notification 15ms apart):
//   "Razon de comunicacion: La transferencia ha sido enviada
//    Nro. de Operacion: 944368
//    Fecha y hora de Operacion: 30/11/2026 11:18:30
//    Cliente Pagador: FABRIZIO ALEJANDRO CORBETA DOMINGUEZ
//    Nro. de Cuenta del Pagador: 01-00334616-09
//    Moneda y Monto: PYG. 438.000
//    Entidad Beneficiaria: COOPERATIVA COOMECIPAR LTDA
//    Cliente Beneficiario: FABRIZIO ALEJANDRO CORBETA DOMINGUEZ
//    Nro. de Cuenta del Beneficiario: 1311310017"
// Field captures stop before the next known label as well as newline/EOF so
// multiline and single-line variants produce the exact same Purchase.
object ContinentalTransferExtractor : BankNotificationExtractor {
    private const val NEXT_FIELD_BOUNDARY =
        """(?=\s+(?:Nro\.\s+de\s+|Fecha\s+y\s+hora|Cliente\s+|Entidad\s+|Moneda\s+y\s+Monto|Comentario\s+del\s+cliente|Razon\s+de\s+comunicacion)\b|\r|\n|$)"""

    private val INCOMING_REASON_PATTERN = Regex(
        """Razon de comunicacion:\s*Transferencia acreditada en cuenta""",
        RegexOption.IGNORE_CASE
    )
    private val OUTGOING_REASON_PATTERN = Regex(
        """Razon de comunicacion:\s*La transferencia ha sido enviada""",
        RegexOption.IGNORE_CASE
    )
    private val PAYER_ENTITY_PATTERN = Regex(
        """Entidad Pagadora:\s*(.+?)$NEXT_FIELD_BOUNDARY""",
        RegexOption.IGNORE_CASE
    )
    private val BENEFICIARY_ENTITY_PATTERN = Regex(
        """Entidad Beneficiaria:\s*(.+?)$NEXT_FIELD_BOUNDARY""",
        RegexOption.IGNORE_CASE
    )
    private val AMOUNT_PATTERN = Regex(
        """Moneda y Monto:\s*(PYG\.?|Gs\.?|₲|USD\.?)\s*([\d.,]+)""",
        RegexOption.IGNORE_CASE
    )
    private val COMMENT_PATTERN = Regex(
        """Comentario del cliente:\s*(.+?)$NEXT_FIELD_BOUNDARY""",
        RegexOption.IGNORE_CASE
    )

    override fun extract(title: String, text: String): List<Purchase> {
        val isIncoming = INCOMING_REASON_PATTERN.containsMatchIn(text)
        val isOutgoing = !isIncoming && OUTGOING_REASON_PATTERN.containsMatchIn(text)
        if (!isIncoming && !isOutgoing) return emptyList()

        val amountMatch = AMOUNT_PATTERN.find(text) ?: return emptyList()
        val currencyToken = amountMatch.groupValues[1].trim().uppercase()
        val rawAmount = amountMatch.groupValues[2].trim()
        val cleanAmount = if (currencyToken.startsWith("USD")) {
            if (rawAmount.contains(",") && !rawAmount.contains(".")) {
                rawAmount.replace(",", ".")
            } else {
                rawAmount.replace(",", "")
            }
        } else {
            rawAmount.replace(".", "").replace(",", "")
        }
        if (cleanAmount.isBlank()) return emptyList()

        val counterparty = if (isIncoming) {
            PAYER_ENTITY_PATTERN.find(text)?.groupValues?.get(1)?.trim()?.takeIf { it.isNotBlank() }
        } else {
            BENEFICIARY_ENTITY_PATTERN.find(text)?.groupValues?.get(1)?.trim()?.takeIf { it.isNotBlank() }
        }

        val comment = COMMENT_PATTERN.find(text)?.groupValues?.get(1)?.trim()
            ?.takeIf { it.isNotBlank() && !it.equals("SIN COMENTARIO", ignoreCase = true) }

        val merchant = buildString {
            if (isIncoming) {
                append("Transferencia")
                if (counterparty != null) append(" $counterparty")
            } else {
                append("Transferencia")
                if (counterparty != null) append(" a $counterparty") else append(" enviada")
            }
            if (comment != null) append(" - $comment")
        }

        return listOf(
            Purchase(
                amount = cleanAmount,
                cardText = "Banco Continental",
                merchant = merchant,
                nature = if (isIncoming) TransactionNature.INCOME else TransactionNature.EXPENSE,
                preferDepository = true
            )
        )
    }
}

// Cooperativa Coomecipar (app push via py.coop.coomercipar.institucional and
// SMS shortcode 88177 via Google/Samsung Messages).
// Real incoming transfer pushes observed live:
//   "Coomecipar informa: Ha recibido una transferencia de BANCO CONTINENTAL S.A.E.C.A.,a su caja de ahorros nro. 11-131131-001-7 de Gs. 438.000. 30-11-2026 11:18:43"
//   "Coomecipar informa: Ha recibido una transferencia de ITAU S.A.,a su caja de ahorros nro. 11-131131-001-7 de Gs. 223.273. 30-11-2026 11:19:33"
// Real savings-account debit SMS observed live:
//   "Coomecipar informa: Se ha debitado de su caja de ahorros nro. 11-131131-001-7 el monto de Gs. 660.000, a traves de la Serviweb.30-11-2026 13:42:25"
// Account digits are intentionally omitted from cardText so CardTextMatcher
// matches the depository account ("Coomecipar LTDA") rather than the loan
// account ("Coomecipar").
object CoomeciparExtractor : BankNotificationExtractor {
    private val INCOMING_TRANSFER_PATTERN = Regex(
        """Coomecipar informa:\s*Ha recibido una transferencia de\s+(.+?)\s*,?\s*a su caja de ahorros nro\.\s*[\d-]+\s+de\s+(?:Gs\.?|PYG\.?|₲)\s*([\d.]+)""",
        RegexOption.IGNORE_CASE
    )
    private val DEBIT_PATTERN = Regex(
        """Coomecipar informa:\s*Se ha debitado de su caja de ahorros nro\.\s*[\d-]+\s+el monto de\s+(?:Gs\.?|PYG\.?|₲)\s*([\d.]+)(?:\s*,\s*(.+?))?\.?\s*\d{2}[-/]\d{2}[-/]\d{4}""",
        RegexOption.IGNORE_CASE
    )

    override fun extract(title: String, text: String): List<Purchase> {
        val incoming = INCOMING_TRANSFER_PATTERN.findAll(text).mapNotNull { match ->
            val sender = match.groupValues[1].trim().trimEnd(',').trim()
            val cleanAmount = match.groupValues[2].replace(".", "").trim()
            if (cleanAmount.isBlank()) return@mapNotNull null

            Purchase(
                amount = cleanAmount,
                cardText = "Coomecipar LTDA",
                merchant = if (sender.isNotBlank()) "Transferencia $sender" else "Transferencia recibida",
                nature = TransactionNature.INCOME,
                preferDepository = true
            )
        }

        val debits = DEBIT_PATTERN.findAll(text).mapNotNull { match ->
            val cleanAmount = match.groupValues[1].replace(".", "").trim()
            val channelDetail = match.groupValues[2].trim().trimEnd('.').trim().takeIf { it.isNotBlank() }
            if (cleanAmount.isBlank()) return@mapNotNull null

            Purchase(
                amount = cleanAmount,
                cardText = "Coomecipar LTDA",
                merchant = if (channelDetail != null) "Débito $channelDetail" else "Débito caja de ahorros",
                nature = TransactionNature.EXPENSE,
                preferDepository = true
            )
        }

        return (incoming + debits).distinct().toList()
    }
}

// Basa Capital (com.basa_capital.basa_capital) mutual fund redemption push.
// Real notification observed live:
//   title: "Fabrizio Alejandro tu rescate ha sido aprobado"
//   text:  "✅ Tu rescate de 223.573 PYG de Fondo Mutuo Vista Guaraníes, se encuentra aprobado, en minutos se acreditara a tu cuenta seleccionada. Seguimos cuidando tu inversión."
// A redemption ("rescate") is an outflow (EXPENSE) from the mutual fund
// account. The notification does not specify the destination bank account;
// when the destination bank posts its own credit/transfer notification, the
// backend's AutoTransferMatchable pairs both legs into a transfer.
object BasaCapitalExtractor : BankNotificationExtractor {
    private val RESCATE_PATTERN = Regex(
        """rescate\s+de\s+([\d.,]+)\s*(PYG|Gs\.?|₲|USD)\s+de\s+(.+?)(?:,|\s+se\s+encuentra|\s+fue\s+aprobado|\.)""",
        RegexOption.IGNORE_CASE
    )

    override fun extract(title: String, text: String): List<Purchase> {
        // Only capture approved redemptions; skip pending requests or rejections.
        if (!text.contains("aprobado", ignoreCase = true) && !title.contains("aprobado", ignoreCase = true)) {
            return emptyList()
        }

        return RESCATE_PATTERN.findAll(text).mapNotNull { match ->
            val rawAmount = match.groupValues[1].trim()
            val currency = match.groupValues[2].trim().uppercase()
            val fundName = match.groupValues[3].trim()

            val cleanAmount = if (currency == "USD") {
                if (rawAmount.contains(",") && !rawAmount.contains(".")) {
                    rawAmount.replace(",", ".")
                } else {
                    rawAmount.replace(",", "")
                }
            } else {
                rawAmount.replace(".", "").replace(",", "")
            }

            if (cleanAmount.isBlank() || fundName.isBlank()) return@mapNotNull null

            Purchase(
                amount = cleanAmount,
                cardText = "Basa Capital $fundName",
                merchant = "Rescate $fundName",
                nature = TransactionNature.EXPENSE
            )
        }.toList()
    }
}

object BankNotificationExtractors {
    private val SMS_EXTRACTORS: List<BankNotificationExtractor> = listOf(
        ContinentalSmsExtractor,
        GnbSmsExtractor,
        ItauSmsExtractor,
        CoomeciparExtractor
    )

    private val BY_PACKAGE: Map<String, List<BankNotificationExtractor>> = mapOf(
        "com.google.android.apps.walletnfcrel" to listOf(WalletTapExtractor),
        "py.com.elcomercio.retailbanking" to listOf(UenoBankExtractor),
        "com.google.android.apps.messaging" to SMS_EXTRACTORS,
        // Samsung Messages is the default SMS app on Samsung phones (Google
        // Messages isn't installed/used there) -- same SMS text, same
        // extractors, just a different package posting the notification.
        "com.samsung.android.messaging" to SMS_EXTRACTORS,
        "py.com.bancontinental.contiapp" to listOf(ContinentalCashbackExtractor, ContinentalTransferExtractor),
        "py.coop.coomercipar.institucional" to listOf(CoomeciparExtractor),
        "com.basa_capital.basa_capital" to listOf(BasaCapitalExtractor)
    )

    fun forPackage(packageName: String): List<BankNotificationExtractor> = BY_PACKAGE[packageName] ?: emptyList()

    val watchedPackages: Set<String> get() = BY_PACKAGE.keys
}
