package py.com.cdco.financespy.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class MerchantCatalogItemDto(
    val id: String,
    val name: String,
    val unit_price: Double? = null,
    val unit_of_measure: String = "unit",
    val currency: String = "PYG"
)

@Serializable
data class MerchantDto(
    val id: String,
    val name: String,
    val commercial_name: String? = null,
    val legal_name: String? = null,
    val tax_id: String? = null,
    val type: String,
    val catalog_items: List<MerchantCatalogItemDto> = emptyList()
)
