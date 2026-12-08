package py.com.cdco.financespy.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class SuggestedAccountDto(
    val id: String,
    val name: String,
    val account_type: String? = null,
    val currency: String? = null
)

@Serializable
data class SuggestedCategoryDto(
    val id: String,
    val name: String,
    val color: String? = null,
    val icon: String? = null
)

@Serializable
data class SuggestedMerchantDto(
    val id: String,
    val name: String
)

@Serializable
data class SuggestedFuelLineDto(
    val fuel_type: String = "nafta",
    val brand: String? = null,
    val liters: Double = 0.0,
    val cost: Double = 0.0
)

@Serializable
data class SuggestedFuelLogDto(
    val fleet_vehicle_id: String,
    val vehicle_plate: String? = null,
    val lines: List<SuggestedFuelLineDto> = emptyList()
)

@Serializable
data class SuggestedLineItemDto(
    val description: String,
    val quantity: Double = 1.0,
    val unit_price: Double? = null,
    val unit_of_measure: String? = null,
    val total: Double? = null,
    val currency: String = "PYG"
)

@Serializable
data class TransactionSuggestionDto(
    val name: String,
    val amount: Double? = null,
    val amount_cents: Long = 0L,
    val currency: String = "PYG",
    val date: String,
    val nature: String = "expense",
    val notes: String? = null,
    val payment_method: String? = null,
    val suggested_account: SuggestedAccountDto? = null,
    val suggested_category: SuggestedCategoryDto? = null,
    val suggested_merchant: SuggestedMerchantDto? = null,
    val suggested_fuel_log: SuggestedFuelLogDto? = null,
    val line_items: List<SuggestedLineItemDto> = emptyList()
)

@Serializable
data class AnalyzedInvoicePayloadDto(
    val merchant: String? = null,
    val legal_name: String? = null,
    val commercial_name: String? = null,
    val date: String? = null,
    val amount: Double? = null,
    val currency: String = "PYG",
    val invoice_number: String? = null,
    val tax_id: String? = null,
    val payment_method: String? = null,
    val direction: String = "expense",
    val summary: String? = null
)

@Serializable
data class InvoiceAnalysisResponseDto(
    val invoice: AnalyzedInvoicePayloadDto,
    val suggestion: TransactionSuggestionDto
)

@Serializable
data class ParseTextTransactionsRequest(
    val text: String
)

@Serializable
data class ParsedTextTransactionsResponseDto(
    val items: List<TransactionSuggestionDto> = emptyList(),
    val count: Int = 0
)

/**
 * In-memory prefilled draft transferred when the user taps "Editar detalles"
 * from the 1-tap AI quick sheet to open the full TransactionFormScreen.
 */
data class QuickCaptureDraft(
    val accountId: String? = null,
    val name: String = "",
    val amountText: String = "",
    val nature: String = "expense",
    val date: String = "",
    val categoryId: String? = null,
    val merchantId: String? = null,
    val notes: String = "",
    val suggestedFuelLog: SuggestedFuelLogDto? = null,
    val lineItems: List<SuggestedLineItemDto> = emptyList(),
    val invoicePhotoBytes: ByteArray? = null,
    val invoicePhotoName: String? = null,
    val invoicePhotoContentType: String? = null
)
