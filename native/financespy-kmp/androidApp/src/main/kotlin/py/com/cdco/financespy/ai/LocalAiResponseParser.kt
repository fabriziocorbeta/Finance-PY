package py.com.cdco.financespy.ai

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import py.com.cdco.financespy.api.dto.AccountDto
import py.com.cdco.financespy.api.dto.AnalyzedInvoicePayloadDto
import py.com.cdco.financespy.api.dto.CategoryDto
import py.com.cdco.financespy.api.dto.InvoiceAnalysisResponseDto
import py.com.cdco.financespy.api.dto.MerchantDto
import py.com.cdco.financespy.api.dto.ParsedTextTransactionsResponseDto
import py.com.cdco.financespy.api.dto.SuggestedAccountDto
import py.com.cdco.financespy.api.dto.SuggestedCategoryDto
import py.com.cdco.financespy.api.dto.SuggestedLineItemDto
import py.com.cdco.financespy.api.dto.SuggestedMerchantDto
import py.com.cdco.financespy.api.dto.TransactionSuggestionDto
import py.com.cdco.financespy.sync.currentIsoDate

internal object LocalAiResponseParser {
    private val jsonParser = Json { ignoreUnknownKeys = true; isLenient = true }

    fun buildInvoiceResponse(
        rawOutput: String,
        accounts: List<AccountDto>,
        categories: List<CategoryDto>,
        merchants: List<MerchantDto>,
        todayIso: String = currentIsoDate()
    ): InvoiceAnalysisResponseDto {
        val obj = parseJsonObject(rawOutput)
        val currency = normalizeCurrency(obj.string("currency"), defaultCurrency = "PYG")
        val rawAmount = obj.amount("amount", currency) ?: obj.amount("total", currency)
        val merchantName = obj.string("commercial_name")
            ?: obj.string("merchant")
            ?: obj.string("legal_name")
        if (rawAmount == null && merchantName.isNullOrBlank()) {
            throw IllegalStateException("El modelo local no pudo extraer comercio ni monto de la factura")
        }

        val taxId = obj.string("tax_id")
        val invoiceNumber = obj.string("invoice_number")
        val date = normalizeDate(obj.string("date"), todayIso)
        val direction = if (obj.string("direction").equals("income", ignoreCase = true)) "income" else "expense"
        val paymentMethod = obj.string("payment_method")?.lowercase()
        val lineItems = extractLineItems(obj["line_items"], currency)

        val matchedMerchant = matchMerchant(taxId, listOfNotNull(merchantName, obj.string("legal_name")), merchants)
        val matchedCategory = matchCategory(
            explicitName = obj.string("category_name") ?: obj.string("category"),
            merchantLabel = merchantName.orEmpty(),
            itemsText = lineItems.joinToString(" ") { it.description },
            categories = categories
        )
        val matchedAccount = matchAccount(paymentMethod, currency, accounts)

        val displayMerchant = matchedMerchant?.name ?: merchantName ?: "Factura"
        val notes = listOfNotNull(
            invoiceNumber?.let { "Factura $it" },
            taxId?.let { "RUC $it" }
        ).joinToString(" · ").ifBlank { null }

        return InvoiceAnalysisResponseDto(
            invoice = AnalyzedInvoicePayloadDto(
                merchant = merchantName,
                legal_name = obj.string("legal_name"),
                commercial_name = obj.string("commercial_name") ?: merchantName,
                date = date,
                amount = rawAmount,
                currency = currency,
                invoice_number = invoiceNumber,
                tax_id = taxId,
                payment_method = paymentMethod,
                direction = direction,
                summary = obj.string("summary")
            ),
            suggestion = TransactionSuggestionDto(
                name = displayMerchant,
                amount = rawAmount,
                amount_cents = toAmountCents(rawAmount, currency),
                currency = currency,
                date = date,
                nature = direction,
                notes = notes,
                payment_method = paymentMethod,
                suggested_account = matchedAccount?.let {
                    SuggestedAccountDto(id = it.id, name = it.name, account_type = it.account_type, currency = it.currency)
                },
                suggested_category = matchedCategory?.let {
                    SuggestedCategoryDto(id = it.id, name = it.name, color = it.color, icon = it.icon)
                },
                suggested_merchant = matchedMerchant?.let {
                    SuggestedMerchantDto(id = it.id, name = it.name)
                },
                line_items = lineItems
            )
        )
    }

    fun buildTextResponse(
        rawOutput: String,
        defaultCurrency: String,
        accounts: List<AccountDto>,
        categories: List<CategoryDto>,
        merchants: List<MerchantDto>,
        todayIso: String = currentIsoDate()
    ): ParsedTextTransactionsResponseDto {
        val obj = parseJsonObject(rawOutput)
        val rawItems = (obj["items"] as? JsonArray) ?: JsonArray(emptyList())
        val suggestions = rawItems.mapNotNull { elem ->
            val itemObj = elem as? JsonObject ?: return@mapNotNull null
            val currency = normalizeCurrency(itemObj.string("currency"), defaultCurrency = defaultCurrency)
            val amount = itemObj.amount("amount", currency) ?: return@mapNotNull null
            if (amount <= 0.0) return@mapNotNull null

            val name = itemObj.string("name") ?: itemObj.string("merchant") ?: return@mapNotNull null
            val direction = if (itemObj.string("direction").equals("income", ignoreCase = true)) "income" else "expense"
            val paymentMethod = itemObj.string("payment_method")?.lowercase()
            val matchedMerchant = matchMerchant(null, listOfNotNull(itemObj.string("merchant"), name), merchants)
            val matchedCategory = matchCategory(
                explicitName = itemObj.string("category_name") ?: itemObj.string("category"),
                merchantLabel = name,
                itemsText = itemObj.string("notes").orEmpty(),
                categories = categories
            )
            val matchedAccount = matchAccount(paymentMethod, currency, accounts)

            TransactionSuggestionDto(
                name = name,
                amount = amount,
                amount_cents = toAmountCents(amount, currency),
                currency = currency,
                date = normalizeDate(itemObj.string("date"), todayIso),
                nature = direction,
                notes = itemObj.string("notes"),
                payment_method = paymentMethod,
                suggested_account = matchedAccount?.let {
                    SuggestedAccountDto(id = it.id, name = it.name, account_type = it.account_type, currency = it.currency)
                },
                suggested_category = matchedCategory?.let {
                    SuggestedCategoryDto(id = it.id, name = it.name, color = it.color, icon = it.icon)
                },
                suggested_merchant = matchedMerchant?.let {
                    SuggestedMerchantDto(id = it.id, name = it.name)
                }
            )
        }

        return ParsedTextTransactionsResponseDto(items = suggestions, count = suggestions.size)
    }

    fun parseJsonObject(raw: String): JsonObject {
        val stripped = raw
            .replace(Regex("<think>.*?</think>", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.IGNORE_CASE)), "")
            .replace(Regex("```json\\s*", RegexOption.IGNORE_CASE), "")
            .replace("```", "")
            .trim()

        val start = stripped.indexOf('{')
        val end = stripped.lastIndexOf('}')
        val candidate = if (start >= 0 && end > start) stripped.substring(start, end + 1) else stripped

        runCatching {
            val elem = jsonParser.parseToJsonElement(candidate)
            if (elem is JsonObject) return elem
        }

        return recoverTruncatedObject(stripped)
    }

    private fun recoverTruncatedObject(text: String): JsonObject {
        val map = mutableMapOf<String, JsonElement>()
        val keys = listOf(
            "merchant", "legal_name", "commercial_name", "date", "currency",
            "invoice_number", "tax_id", "payment_method", "direction", "category_name", "summary"
        )
        for (key in keys) {
            val m = Regex("\"$key\"\\s*:\\s*\"((?:\\\\.|[^\"\\\\])*)\"").find(text)
            if (m != null) {
                map[key] = JsonPrimitive(m.groupValues[1].replace("\\\"", "\""))
            }
        }
        val amtMatch = Regex("\"amount\"\\s*:\\s*(-?\\d+(?:[.,]\\d+)?|\"(?:\\\\.|[^\"\\\\])*\")").find(text)
        if (amtMatch != null) {
            val rawAmt = amtMatch.groupValues[1].trim('"')
            map["amount"] = JsonPrimitive(rawAmt)
        }
        return JsonObject(map)
    }

    private fun extractLineItems(element: JsonElement?, currency: String): List<SuggestedLineItemDto> {
        val arr = element as? JsonArray ?: return emptyList()
        return arr.mapNotNull { entry ->
            val obj = entry as? JsonObject ?: return@mapNotNull null
            val desc = obj.string("description") ?: obj.string("name") ?: return@mapNotNull null
            val qty = (obj["quantity"] as? JsonPrimitive)?.doubleOrNull?.takeIf { it > 0.0 } ?: 1.0
            val total = obj.amount("total", currency)
            var unitPrice = obj.amount("unit_price", currency)
            if ((unitPrice == null || unitPrice <= 0.0) && total != null && total > 0.0) {
                unitPrice = total / qty
            }
            val resolvedTotal = total ?: unitPrice?.let { it * qty }
            SuggestedLineItemDto(
                description = desc,
                quantity = qty,
                unit_price = unitPrice,
                unit_of_measure = obj.string("unit_of_measure") ?: "unit",
                total = resolvedTotal,
                currency = currency
            )
        }
    }

    private fun matchMerchant(taxId: String?, names: List<String>, merchants: List<MerchantDto>): MerchantDto? {
        val cleanTax = taxId?.trim()?.takeIf { it.isNotBlank() }
        if (cleanTax != null) {
            merchants.firstOrNull { it.tax_id?.trim().equals(cleanTax, ignoreCase = true) }?.let { return it }
        }
        val targets = names.map { normalizeText(it) }.filter { it.isNotBlank() }.toSet()
        if (targets.isEmpty()) return null
        return merchants.firstOrNull { m ->
            val mNames = listOfNotNull(m.name, m.commercial_name, m.legal_name).map { normalizeText(it) }
            mNames.any { it in targets || targets.any { t -> it.contains(t) || t.contains(it) } }
        }
    }

    private fun matchCategory(
        explicitName: String?,
        merchantLabel: String,
        itemsText: String,
        categories: List<CategoryDto>
    ): CategoryDto? {
        if (!explicitName.isNullOrBlank()) {
            val target = normalizeText(explicitName)
            categories.firstOrNull { normalizeText(it.name) == target }?.let { return it }
            categories.firstOrNull {
                val norm = normalizeText(it.name)
                norm.contains(target) || target.contains(norm)
            }?.let { return it }
        }
        val haystack = normalizeText("$merchantLabel $itemsText")
        val keywordMap = listOf(
            listOf("superseis", "stock", "biggie", "supermercado", "despensa") to listOf("supermercado", "despensa", "compras"),
            listOf("petrobras", "copetrol", "puma", "shell", "petropar", "nafta", "diesel") to listOf("combustible", "nafta", "transporte"),
            listOf("farmacia", "punto farma", "farmaoliva", "farmacenter") to listOf("salud", "farmacia"),
            listOf("uber", "bolt", "muv") to listOf("transporte", "uber"),
            listOf("cafeteria", "cafe", "merienda", "medialuna", "panaderia", "restaurante", "almuerzo", "oveja negra") to listOf("merienda", "cafe", "comida", "restaurante")
        )
        for ((kws, catNames) in keywordMap) {
            if (kws.any { haystack.contains(it) }) {
                categories.firstOrNull { cat ->
                    val cn = normalizeText(cat.name)
                    catNames.any { cn.contains(it) }
                }?.let { return it }
            }
        }
        return null
    }

    private fun matchAccount(paymentMethod: String?, currency: String, accounts: List<AccountDto>): AccountDto? {
        if (accounts.isEmpty()) return null
        if (paymentMethod == "cash" || paymentMethod == "contado") {
            accounts.firstOrNull {
                it.name.contains("efectivo", ignoreCase = true) || it.name.contains("caja", ignoreCase = true)
            }?.let { return it }
        }
        if (paymentMethod == "card") {
            accounts.firstOrNull {
                it.account_type.equals("credit_card", ignoreCase = true) ||
                    it.account_type.equals("CreditCard", ignoreCase = true) ||
                    it.name.contains("tarjeta", ignoreCase = true)
            }?.let { return it }
        }
        return accounts.firstOrNull { it.currency.equals(currency, ignoreCase = true) } ?: accounts.first()
    }

    private fun JsonObject.string(key: String): String? {
        val elem = this[key] as? JsonPrimitive ?: return null
        if (!elem.isString && elem.content == "null") return null
        return elem.content.trim().takeIf { it.isNotBlank() && !it.equals("null", ignoreCase = true) }
    }

    fun JsonObject.amount(key: String, currency: String): Double? {
        val elem = this[key] as? JsonPrimitive ?: return null
        val content = elem.content.trim()
        if (content.isBlank() || content.equals("null", ignoreCase = true)) return null
        if (currency.equals("PYG", ignoreCase = true)) {
            if (Regex("^-?\\d+[.,]\\d{1,2}$").matches(content)) {
                return content.replace(",", ".").toDoubleOrNull()
            }
            val digits = content.replace(Regex("[^0-9]"), "")
            return digits.toDoubleOrNull()
        }
        val cleaned = content.replace(Regex("[^0-9.,-]"), "")
        return when {
            cleaned.contains(".") && cleaned.contains(",") -> {
                if (cleaned.lastIndexOf(',') > cleaned.lastIndexOf('.')) {
                    cleaned.replace(".", "").replace(",", ".").toDoubleOrNull()
                } else {
                    cleaned.replace(",", "").toDoubleOrNull()
                }
            }
            cleaned.contains(",") -> cleaned.replace(",", ".").toDoubleOrNull()
            else -> cleaned.toDoubleOrNull()
        }
    }

    private fun normalizeCurrency(raw: String?, defaultCurrency: String): String {
        val code = raw?.trim()?.uppercase().orEmpty()
        return when {
            code.isBlank() || code in setOf("GS", "GS.", "G$", "GUARANI", "GUARANIES", "₲") -> defaultCurrency.uppercase()
            code in setOf("US$", "U\$S", "DOLAR", "DOLARES", "USD") -> "USD"
            code in setOf("R$", "REAL", "REALES", "BRL") -> "BRL"
            code.length == 3 -> code
            else -> defaultCurrency.uppercase()
        }
    }

    private fun normalizeDate(raw: String?, todayIso: String): String {
        val clean = raw?.trim().orEmpty()
        if (Regex("\\d{4}-\\d{2}-\\d{2}").matches(clean)) return clean
        val dmy = Regex("(\\d{2})/(\\d{2})/(\\d{4})").find(clean)
        if (dmy != null) {
            return "${dmy.groupValues[3]}-${dmy.groupValues[2]}-${dmy.groupValues[1]}"
        }
        return todayIso
    }

    private fun normalizeText(text: String): String {
        return text.lowercase()
            .replace('á', 'a').replace('é', 'e').replace('í', 'i').replace('ó', 'o').replace('ú', 'u').replace('ñ', 'n')
            .replace(Regex("[^a-z0-9\\s]"), " ")
            .replace(Regex("\\s+"), " ")
            .trim()
    }

    private fun toAmountCents(amount: Double?, currency: String): Long {
        if (amount == null) return 0L
        return if (currency.equals("PYG", ignoreCase = true)) {
            kotlin.math.abs(amount).toLong()
        } else {
            (kotlin.math.abs(amount) * 100.0).toLong()
        }
    }
}
