package py.com.cdco.financespy.ai

import android.content.Context
import android.util.Log
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.Content
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.SamplerConfig
import com.google.ai.edge.litertlm.ThinkingConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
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
import java.io.File

class LocalLiteRtAiEngine(
    private val context: Context,
    private val preferences: LocalAiPreferences
) : LocalAiAnalyzer {

    private val engineMutex = Mutex()
    private var cachedEngine: Engine? = null
    private var cachedModelPath: String? = null
    private var cachedBackendMode: String? = null

    private val jsonParser = Json { ignoreUnknownKeys = true; isLenient = true }

    override fun isAvailable(): Boolean {
        return preferences.isEnabled() && preferences.getModelPath() != null
    }

    suspend fun close() {
        engineMutex.withLock {
            runCatching { cachedEngine?.close() }
            cachedEngine = null
            cachedModelPath = null
            cachedBackendMode = null
        }
    }

    override suspend fun analyzeInvoice(
        imageBytes: ByteArray,
        contentType: String,
        accounts: List<AccountDto>,
        categories: List<CategoryDto>,
        merchants: List<MerchantDto>
    ): InvoiceAnalysisResponseDto = withContext(Dispatchers.IO) {
        val modelPath = preferences.getModelPath()
            ?: throw IllegalStateException("No hay ningún modelo LiteRT seleccionado")
        val backendMode = preferences.getBackendMode()

        val rawOutput = engineMutex.withLock {
            val engine = getOrInitEngine(modelPath, backendMode)
            val convConfig = ConversationConfig(
                systemInstruction = Contents.of(buildInvoiceSystemPrompt(categories)),
                samplerConfig = SamplerConfig(topK = 20, topP = 0.95, temperature = 0.0),
                maxOutputToken = 1024,
                thinkingConfig = ThinkingConfig(enableThinking = false)
            )
            engine.createConversation(convConfig).use { conversation ->
                val message = conversation.sendMessage(
                    Contents.of(
                        Content.ImageBytes(imageBytes),
                        Content.Text("Extract this receipt/invoice as valid JSON only.")
                    )
                )
                extractTextFromMessage(message)
            }
        }

        val obj = parseJsonObject(rawOutput)
        buildInvoiceResponse(obj, accounts, categories, merchants)
    }

    internal fun buildInvoiceResponse(
        rawOutput: String,
        accounts: List<AccountDto>,
        categories: List<CategoryDto>,
        merchants: List<MerchantDto>
    ): InvoiceAnalysisResponseDto = buildInvoiceResponse(parseJsonObject(rawOutput), accounts, categories, merchants)

    internal fun buildInvoiceResponse(
        obj: JsonObject,
        accounts: List<AccountDto>,
        categories: List<CategoryDto>,
        merchants: List<MerchantDto>
    ): InvoiceAnalysisResponseDto {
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
        val date = normalizeDate(obj.string("date"))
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

    override suspend fun parseTransactionsText(
        text: String,
        defaultCurrency: String,
        accounts: List<AccountDto>,
        categories: List<CategoryDto>,
        merchants: List<MerchantDto>
    ): ParsedTextTransactionsResponseDto = withContext(Dispatchers.IO) {
        val modelPath = preferences.getModelPath()
            ?: throw IllegalStateException("No hay ningún modelo LiteRT seleccionado")
        val backendMode = preferences.getBackendMode()

        val rawOutput = engineMutex.withLock {
            val engine = getOrInitEngine(modelPath, backendMode)
            val convConfig = ConversationConfig(
                systemInstruction = Contents.of(buildTextSystemPrompt(defaultCurrency, categories)),
                samplerConfig = SamplerConfig(topK = 20, topP = 0.95, temperature = 0.0),
                maxOutputToken = 1024,
                thinkingConfig = ThinkingConfig(enableThinking = false)
            )
            engine.createConversation(convConfig).use { conversation ->
                val message = conversation.sendMessage("Extract movements JSON for:\n$text")
                extractTextFromMessage(message)
            }
        }

        val obj = parseJsonObject(rawOutput)
        buildTextResponse(obj, defaultCurrency, accounts, categories, merchants)
    }

    internal fun buildTextResponse(
        rawOutput: String,
        defaultCurrency: String,
        accounts: List<AccountDto>,
        categories: List<CategoryDto>,
        merchants: List<MerchantDto>
    ): ParsedTextTransactionsResponseDto = buildTextResponse(parseJsonObject(rawOutput), defaultCurrency, accounts, categories, merchants)

    internal fun buildTextResponse(
        obj: JsonObject,
        defaultCurrency: String,
        accounts: List<AccountDto>,
        categories: List<CategoryDto>,
        merchants: List<MerchantDto>
    ): ParsedTextTransactionsResponseDto {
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
                date = normalizeDate(itemObj.string("date")),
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

    private fun getOrInitEngine(modelPath: String, backendMode: String): Engine {
        val current = cachedEngine
        if (current != null && cachedModelPath == modelPath && cachedBackendMode == backendMode && current.isInitialized()) {
            return current
        }

        runCatching { current?.close() }
        cachedEngine = null

        val primaryBackend = if (backendMode == LocalAiPreferences.BACKEND_CPU) Backend.CPU() else Backend.GPU()
        val cacheDir = File(context.cacheDir, "litertlm_cache").apply { mkdirs() }.absolutePath

        val engine = try {
            val cfg = EngineConfig(
                modelPath = modelPath,
                backend = primaryBackend,
                visionBackend = primaryBackend,
                maxNumTokens = 2048,
                maxNumImages = 1,
                cacheDir = cacheDir
            )
            Engine(cfg).apply { initialize() }
        } catch (gpuErr: Throwable) {
            if (primaryBackend is Backend.GPU) {
                Log.w("LocalLiteRtAiEngine", "GPU backend init failed, falling back to CPU", gpuErr)
                val cpuCfg = EngineConfig(
                    modelPath = modelPath,
                    backend = Backend.CPU(),
                    visionBackend = Backend.CPU(),
                    maxNumTokens = 2048,
                    maxNumImages = 1,
                    cacheDir = cacheDir
                )
                Engine(cpuCfg).apply { initialize() }
            } else {
                throw gpuErr
            }
        }

        cachedEngine = engine
        cachedModelPath = modelPath
        cachedBackendMode = backendMode
        return engine
    }

    private fun extractTextFromMessage(message: com.google.ai.edge.litertlm.Message): String {
        val parts = message.contents.contents.filterIsInstance<Content.Text>().joinToString("") { it.text }
        return parts.ifBlank { message.toString() }
    }

    private fun parseJsonObject(raw: String): JsonObject {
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

    internal fun JsonObject.amount(key: String, currency: String): Double? {
        val elem = this[key] as? JsonPrimitive ?: return null
        val content = elem.content.trim()
        if (content.isBlank() || content.equals("null", ignoreCase = true)) return null
        if (currency.equals("PYG", ignoreCase = true)) {
            // Avoid turning JSON floats like "25000.0" or "25000.00" into 250000 / 2500000.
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

    private fun normalizeDate(raw: String?): String {
        val clean = raw?.trim().orEmpty()
        if (Regex("\\d{4}-\\d{2}-\\d{2}").matches(clean)) return clean
        val dmy = Regex("(\\d{2})/(\\d{2})/(\\d{4})").find(clean)
        if (dmy != null) {
            return "${dmy.groupValues[3]}-${dmy.groupValues[2]}-${dmy.groupValues[1]}"
        }
        return currentIsoDate()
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

    private fun buildInvoiceSystemPrompt(categories: List<CategoryDto>): String {
        val catNames = categories.map { it.name }.take(40).joinToString(", ")
        return """
            You extract Paraguayan and international invoice/receipt data and respond ONLY with a single valid JSON object (no markdown, no explanation).
            Today's date is ${currentIsoDate()}.
            Available categories: $catNames

            JSON schema:
            {
              "merchant": "Store or commercial name",
              "legal_name": "Razón Social if printed",
              "commercial_name": "Storefront/brand name",
              "date": "YYYY-MM-DD",
              "amount": 25000,
              "currency": "PYG",
              "invoice_number": "001-001-0001234",
              "tax_id": "80012345-6",
              "payment_method": "cash | card | transfer",
              "direction": "expense",
              "category_name": "Exact category from Available categories or null",
              "line_items": [
                { "description": "Item name", "quantity": 1, "unit_price": 25000, "unit_of_measure": "unit", "total": 25000 }
              ]
            }

            CRITICAL RULES:
            - In Paraguay, IVA (10% / 5%) is ALREADY INCLUDED in "TOTAL A PAGAR" / "TOTAL". NEVER add IVA on top of the printed TOTAL.
            - For PYG (Gs./₲), dots and commas like "25.000" or "25,000" are THOUSANDS separators. Output plain integers without separators (e.g. 25000).
            - "tax_id" is the seller's RUC (not the customer's RUC/CI).
            - "payment_method" is "cash" when "CONTADO" is printed unless card is explicitly shown.
            - Keep line_items up to 10 main items.
        """.trimIndent()
    }

    private fun buildTextSystemPrompt(defaultCurrency: String, categories: List<CategoryDto>): String {
        val catNames = categories.map { it.name }.take(40).joinToString(", ")
        return """
            Extract one or multiple financial transactions from casual Spanish/Paraguayan text and respond ONLY with valid JSON.
            Today's date is ${currentIsoDate()}. Default currency is $defaultCurrency.
            Available categories: $catNames

            Return:
            {"items":[{"name":"Almuerzo","merchant":"Almuerzo","amount":25000,"currency":"$defaultCurrency","date":"${currentIsoDate()}","direction":"expense","category_name":"Comida","payment_method":null,"notes":null}]}

            Rules:
            - Split combined inputs (e.g. "Almuerzo 25 mil + Uber 12k" -> 2 items).
            - Convert "25 mil"/"25k" -> 25000, "1,5 millones" -> 1500000.
            - Use "income" only for money received; otherwise "expense".
        """.trimIndent()
    }
}
