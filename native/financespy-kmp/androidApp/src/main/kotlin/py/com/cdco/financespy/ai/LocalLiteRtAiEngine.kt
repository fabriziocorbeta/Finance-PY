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
import py.com.cdco.financespy.api.dto.AccountDto
import py.com.cdco.financespy.api.dto.CategoryDto
import py.com.cdco.financespy.api.dto.InvoiceAnalysisResponseDto
import py.com.cdco.financespy.api.dto.MerchantDto
import py.com.cdco.financespy.api.dto.ParsedTextTransactionsResponseDto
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

        try {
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

            LocalAiResponseParser.buildInvoiceResponse(rawOutput, accounts, categories, merchants)
        } catch (e: Throwable) {
            Log.w("LocalLiteRtAiEngine", "Local invoice analysis failed", e)
            throw e
        }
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

        try {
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

            LocalAiResponseParser.buildTextResponse(rawOutput, defaultCurrency, accounts, categories, merchants)
        } catch (e: Throwable) {
            Log.w("LocalLiteRtAiEngine", "Local text analysis failed", e)
            throw e
        }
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
