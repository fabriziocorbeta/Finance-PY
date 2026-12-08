package py.com.cdco.financespy.ai

import py.com.cdco.financespy.api.dto.AccountDto
import py.com.cdco.financespy.api.dto.CategoryDto
import py.com.cdco.financespy.api.dto.InvoiceAnalysisResponseDto
import py.com.cdco.financespy.api.dto.MerchantDto
import py.com.cdco.financespy.api.dto.ParsedTextTransactionsResponseDto

data class LocalAiModelState(
    val isSupported: Boolean = false,
    val isEnabled: Boolean = false,
    val isImportingModel: Boolean = false,
    val modelName: String? = null,
    val modelSizeBytes: Long = 0L,
    val backendMode: String = "GPU",
    val statusMessage: String? = null
)

interface LocalAiAnalyzer {
    fun isAvailable(): Boolean

    suspend fun analyzeInvoice(
        imageBytes: ByteArray,
        contentType: String,
        accounts: List<AccountDto>,
        categories: List<CategoryDto>,
        merchants: List<MerchantDto>
    ): InvoiceAnalysisResponseDto

    suspend fun parseTransactionsText(
        text: String,
        defaultCurrency: String,
        accounts: List<AccountDto>,
        categories: List<CategoryDto>,
        merchants: List<MerchantDto>
    ): ParsedTextTransactionsResponseDto
}
