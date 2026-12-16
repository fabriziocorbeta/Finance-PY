package py.com.cdco.financespy.screens

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import py.com.cdco.financespy.ai.LocalAiAnalyzer
import py.com.cdco.financespy.api.FinancePyApi
import py.com.cdco.financespy.api.dto.AccountDto
import py.com.cdco.financespy.api.dto.CategoryDto
import py.com.cdco.financespy.api.dto.CreateTransactionBody
import py.com.cdco.financespy.api.dto.MerchantDto
import py.com.cdco.financespy.api.dto.QuickCaptureDraft
import py.com.cdco.financespy.api.dto.SuggestedFuelLogDto
import py.com.cdco.financespy.api.dto.SuggestedLineItemDto
import py.com.cdco.financespy.api.dto.TransactionFuelLogLineRequestDto
import py.com.cdco.financespy.api.dto.TransactionFuelLogRequestDto
import py.com.cdco.financespy.api.dto.TransactionSuggestionDto
import py.com.cdco.financespy.sync.OfflineOutbox
import py.com.cdco.financespy.sync.currentIsoDate
import py.com.cdco.financespy.utils.describeForUser

enum class QuickCaptureMode {
    INVOICE,
    TEXT
}

data class EditableQuickTextItem(
    val id: String,
    val name: String,
    val amountText: String,
    val currency: String,
    val date: String,
    val nature: String,
    val categoryId: String?,
    val categoryName: String?,
    val categoryColor: String?,
    val merchantId: String?,
    val notes: String?
)

data class SelectableInvoiceLineItem(
    val index: Int,
    val item: SuggestedLineItemDto,
    val selected: Boolean = true
)

data class QuickCaptureUiState(
    val mode: QuickCaptureMode = QuickCaptureMode.INVOICE,
    val isAnalyzing: Boolean = false,
    val isSaving: Boolean = false,
    val analysisCompleted: Boolean = false,
    val error: String? = null,
    val accounts: List<AccountDto> = emptyList(),
    val categories: List<CategoryDto> = emptyList(),
    val merchants: List<MerchantDto> = emptyList(),

    // Invoice mode fields
    val invoiceBytes: ByteArray? = null,
    val invoiceFileName: String? = null,
    val invoiceContentType: String? = null,
    val name: String = "",
    val amountText: String = "",
    val currency: String = "PYG",
    val date: String = currentIsoDate(),
    val nature: String = "expense",
    val selectedAccountId: String? = null,
    val selectedCategoryId: String? = null,
    val selectedMerchantId: String? = null,
    val selectedMerchantName: String? = null,
    val lineItems: List<SelectableInvoiceLineItem> = emptyList(),
    val notes: String = "",
    val taxId: String? = null,
    val invoiceNumber: String? = null,
    val suggestedFuelLog: SuggestedFuelLogDto? = null,
    val analysisSourceLabel: String? = null,

    // Text mode fields
    val rawTextInput: String = "",
    val parsedItems: List<EditableQuickTextItem> = emptyList()
)

class QuickCaptureViewModel(
    private val scope: CoroutineScope,
    private val api: FinancePyApi,
    private val outbox: OfflineOutbox? = null,
    private val localAiAnalyzer: LocalAiAnalyzer? = null
) {
    private val _state = MutableStateFlow(QuickCaptureUiState())
    val state: StateFlow<QuickCaptureUiState> = _state.asStateFlow()

    init {
        loadReferenceData()
    }

    private fun loadReferenceData() {
        scope.launch {
            val allAccounts = outbox?.cachedList("accounts", AccountDto.serializer()) {
                api.fetchAllAccounts()
            } ?: runCatching { api.fetchAllAccounts() }.getOrDefault(emptyList())

            val transactional = allAccounts.filter { acc ->
                val type = acc.account_type
                val isTransactional = type.equals("Depository", ignoreCase = true) ||
                    type.equals("CreditCard", ignoreCase = true)
                val isNotScheduledSavings = !acc.subtype.equals("scheduled_savings", ignoreCase = true)
                isTransactional && isNotScheduledSavings
            }.ifEmpty { allAccounts }

            val current = _state.value
            val fallbackAccountId = current.selectedAccountId ?: transactional.firstOrNull()?.id
            _state.value = current.copy(
                accounts = transactional,
                selectedAccountId = fallbackAccountId
            )
        }
        scope.launch {
            val categories = outbox?.cachedList("categories", CategoryDto.serializer()) {
                api.fetchCategories()
            } ?: runCatching { api.fetchCategories() }.getOrDefault(emptyList())
            _state.value = _state.value.copy(categories = categories)
        }
        scope.launch {
            val merchants = outbox?.cachedList("merchants", MerchantDto.serializer()) {
                api.fetchMerchants()
            } ?: runCatching { api.fetchMerchants() }.getOrDefault(emptyList())
            _state.value = _state.value.copy(merchants = merchants)
        }
    }

    fun startInvoiceAnalysis(bytes: ByteArray, fileName: String, contentType: String) {
        val current = _state.value
        _state.value = current.copy(
            mode = QuickCaptureMode.INVOICE,
            isAnalyzing = true,
            isSaving = false,
            analysisCompleted = false,
            error = null,
            invoiceBytes = bytes,
            invoiceFileName = fileName,
            invoiceContentType = contentType,
            name = "",
            amountText = "",
            date = currentIsoDate(),
            nature = "expense",
            notes = "",
            taxId = null,
            invoiceNumber = null,
            suggestedFuelLog = null,
            analysisSourceLabel = null
        )

        scope.launch {
            val isImage = !contentType.contains("pdf", ignoreCase = true) &&
                !fileName.endsWith(".pdf", ignoreCase = true)
            val useLocal = isImage && localAiAnalyzer?.isAvailable() == true

            val localResult = if (useLocal) {
                runCatching {
                    val s = _state.value
                    localAiAnalyzer!!.analyzeInvoice(
                        imageBytes = bytes,
                        contentType = contentType,
                        accounts = s.accounts,
                        categories = s.categories,
                        merchants = s.merchants
                    )
                }
            } else {
                null
            }

            if (localResult != null && localResult.isSuccess) {
                val res = localResult.getOrThrow()
                applyInvoiceAnalysis(
                    taxId = res.invoice.tax_id,
                    invoiceNumber = res.invoice.invoice_number,
                    suggestion = res.suggestion,
                    sourceLabel = "IA Local (LiteRT)"
                )
                return@launch
            }

            runCatching {
                api.analyzeInvoicePhoto(bytes, fileName, contentType)
            }.onSuccess { res ->
                applyInvoiceAnalysis(
                    taxId = res.invoice.tax_id,
                    invoiceNumber = res.invoice.invoice_number,
                    suggestion = res.suggestion,
                    sourceLabel = "IA Servidor"
                )
            }.onFailure { e ->
                val localErr = localResult?.exceptionOrNull()?.message
                val formatted = e.describeForUser()
                _state.value = _state.value.copy(
                    isAnalyzing = false,
                    analysisCompleted = false,
                    error = if (localErr != null) "$formatted\n(IA local: $localErr)" else formatted
                )
            }
        }
    }

    fun retryInvoiceAnalysis() {
        val s = _state.value
        val bytes = s.invoiceBytes ?: return
        val name = s.invoiceFileName ?: "factura.jpg"
        val mime = s.invoiceContentType ?: "image/jpeg"
        startInvoiceAnalysis(bytes, name, mime)
    }

    private fun applyInvoiceAnalysis(
        taxId: String?,
        invoiceNumber: String?,
        suggestion: TransactionSuggestionDto,
        sourceLabel: String? = null
    ) {
        val current = _state.value
        val resolvedAccountId = suggestion.suggested_account?.id
            ?.takeIf { id -> current.accounts.isEmpty() || current.accounts.any { it.id == id } }
            ?: current.selectedAccountId
            ?: current.accounts.firstOrNull()?.id

        val formattedAmount = formatEditableAmount(suggestion.amount, suggestion.currency)
        val selectableItems = suggestion.line_items.mapIndexed { idx, li ->
            SelectableInvoiceLineItem(index = idx, item = li, selected = true)
        }

        _state.value = current.copy(
            isAnalyzing = false,
            analysisCompleted = true,
            error = null,
            name = suggestion.name,
            amountText = formattedAmount,
            currency = suggestion.currency,
            date = suggestion.date.ifBlank { currentIsoDate() },
            nature = if (suggestion.nature == "income") "income" else "expense",
            selectedAccountId = resolvedAccountId,
            selectedCategoryId = suggestion.suggested_category?.id,
            selectedMerchantId = suggestion.suggested_merchant?.id,
            selectedMerchantName = suggestion.suggested_merchant?.name,
            lineItems = selectableItems,
            notes = suggestion.notes.orEmpty(),
            taxId = taxId,
            invoiceNumber = invoiceNumber,
            suggestedFuelLog = suggestion.suggested_fuel_log,
            analysisSourceLabel = sourceLabel
        )

        // Refresh merchants list in background so the newly learned business is immediately selectable
        scope.launch {
            runCatching { api.fetchMerchants() }.onSuccess { fresh ->
                _state.value = _state.value.copy(merchants = fresh)
            }
        }
    }

    fun openTextMode(prefill: String = "") {
        val current = _state.value
        _state.value = current.copy(
            mode = QuickCaptureMode.TEXT,
            isAnalyzing = false,
            isSaving = false,
            analysisCompleted = false,
            error = null,
            rawTextInput = prefill,
            parsedItems = emptyList()
        )
    }

    fun updateRawTextInput(value: String) {
        _state.value = _state.value.copy(rawTextInput = value, error = null)
    }

    fun analyzeText() {
        val text = _state.value.rawTextInput.trim()
        if (text.isBlank()) {
            _state.value = _state.value.copy(error = "Escribí al menos un movimiento (ej: Almuerzo 25 mil + Uber 12k)")
            return
        }

        scope.launch {
            _state.value = _state.value.copy(isAnalyzing = true, error = null)
            val useLocal = localAiAnalyzer?.isAvailable() == true
            val localResult = if (useLocal) {
                runCatching {
                    val s = _state.value
                    val defaultCurrency = s.accounts.firstOrNull { it.id == s.selectedAccountId }?.currency ?: "PYG"
                    localAiAnalyzer!!.parseTransactionsText(
                        text = text,
                        defaultCurrency = defaultCurrency,
                        accounts = s.accounts,
                        categories = s.categories,
                        merchants = s.merchants
                    )
                }
            } else {
                null
            }

            val usedLocal = localResult != null && localResult.isSuccess && localResult.getOrNull()?.items?.isNotEmpty() == true
            val finalResult = if (usedLocal) {
                localResult!!
            } else {
                runCatching { api.parseTransactionsText(text) }
            }
            val sourceLabel = if (usedLocal) "IA Local (LiteRT)" else "IA Servidor"

            finalResult.onSuccess { response ->
                if (response.items.isEmpty()) {
                    _state.value = _state.value.copy(
                        isAnalyzing = false,
                        error = "No se detectaron montos válidos. Probá con algo como: Almuerzo 25 mil + Uber 12k"
                    )
                    return@onSuccess
                }

                val current = _state.value
                val firstSuggestedAcc = response.items.firstNotNullOfOrNull { it.suggested_account?.id }
                    ?.takeIf { id -> current.accounts.isEmpty() || current.accounts.any { it.id == id } }
                    ?: current.selectedAccountId
                    ?: current.accounts.firstOrNull()?.id

                val mapped = response.items.mapIndexed { idx, item ->
                    EditableQuickTextItem(
                        id = "item_${idx}_${item.name.hashCode()}",
                        name = item.name,
                        amountText = formatEditableAmount(item.amount, item.currency),
                        currency = item.currency,
                        date = item.date.ifBlank { currentIsoDate() },
                        nature = if (item.nature == "income") "income" else "expense",
                        categoryId = item.suggested_category?.id,
                        categoryName = item.suggested_category?.name,
                        categoryColor = item.suggested_category?.color,
                        merchantId = item.suggested_merchant?.id,
                        notes = item.notes
                    )
                }

                _state.value = current.copy(
                    isAnalyzing = false,
                    analysisCompleted = true,
                    analysisSourceLabel = sourceLabel,
                    selectedAccountId = firstSuggestedAcc,
                    parsedItems = mapped,
                    error = null
                )
            }.onFailure { e ->
                _state.value = _state.value.copy(
                    isAnalyzing = false,
                    error = e.describeForUser()
                )
            }
        }
    }

    fun removeParsedItem(itemId: String) {
        val remaining = _state.value.parsedItems.filterNot { it.id == itemId }
        _state.value = _state.value.copy(
            parsedItems = remaining,
            analysisCompleted = remaining.isNotEmpty()
        )
    }

    fun updateParsedItemCategory(itemId: String, categoryId: String?) {
        val cat = _state.value.categories.firstOrNull { it.id == categoryId }
        val updated = _state.value.parsedItems.map { item ->
            if (item.id != itemId) item
            else item.copy(
                categoryId = cat?.id,
                categoryName = cat?.name,
                categoryColor = cat?.color
            )
        }
        _state.value = _state.value.copy(parsedItems = updated)
    }

    fun updateName(value: String) { _state.value = _state.value.copy(name = value) }
    fun updateAmountText(value: String) { _state.value = _state.value.copy(amountText = value) }
    fun updateDate(value: String) { _state.value = _state.value.copy(date = value) }
    fun updateNature(value: String) { _state.value = _state.value.copy(nature = value) }
    fun updateSelectedAccountId(value: String?) { _state.value = _state.value.copy(selectedAccountId = value) }
    fun updateSelectedCategoryId(value: String?) { _state.value = _state.value.copy(selectedCategoryId = value) }
    fun updateSelectedMerchantId(value: String?) {
        val name = _state.value.merchants.firstOrNull { it.id == value }?.name
        _state.value = _state.value.copy(selectedMerchantId = value, selectedMerchantName = name)
    }

    fun toggleLineItem(index: Int) {
        val current = _state.value
        val updated = current.lineItems.map { entry ->
            if (entry.index == index) entry.copy(selected = !entry.selected) else entry
        }
        val selectedSum = updated.filter { it.selected }.sumOf { entry ->
            entry.item.total ?: ((entry.item.unit_price ?: 0.0) * entry.item.quantity)
        }
        val newAmount = if (selectedSum > 0.0) {
            formatEditableAmount(selectedSum, current.currency)
        } else {
            current.amountText
        }
        _state.value = current.copy(lineItems = updated, amountText = newAmount)
    }

    fun buildFormDraft(): QuickCaptureDraft {
        val s = _state.value
        return QuickCaptureDraft(
            accountId = s.selectedAccountId,
            name = s.name,
            amountText = s.amountText,
            nature = s.nature,
            date = s.date,
            categoryId = s.selectedCategoryId,
            merchantId = s.selectedMerchantId,
            notes = s.notes,
            suggestedFuelLog = s.suggestedFuelLog,
            lineItems = s.lineItems.filter { it.selected }.map { it.item },
            invoicePhotoBytes = s.invoiceBytes,
            invoicePhotoName = s.invoiceFileName,
            invoicePhotoContentType = s.invoiceContentType
        )
    }

    fun saveInvoice(
        latitude: Double? = null,
        longitude: Double? = null,
        onSaved: () -> Unit
    ) {
        val s = _state.value
        val accountId = s.selectedAccountId
        if (accountId.isNullOrBlank()) {
            _state.value = s.copy(error = "Seleccioná una cuenta")
            return
        }
        if (s.name.isBlank()) {
            _state.value = s.copy(error = "Ingresá el comercio o descripción")
            return
        }
        val parsedAmount = s.amountText.replace(",", ".").toDoubleOrNull()
        if (parsedAmount == null || parsedAmount <= 0.0) {
            _state.value = s.copy(error = "Ingresá un importe válido mayor a cero")
            return
        }

        val fuelPayload = s.suggestedFuelLog?.takeIf { it.lines.isNotEmpty() }?.let { fl ->
            TransactionFuelLogRequestDto(
                fleet_vehicle_id = fl.fleet_vehicle_id,
                odometer = null,
                notes = null,
                fuel_log_lines_attributes = fl.lines.map { line ->
                    TransactionFuelLogLineRequestDto(
                        fuel_type = line.fuel_type,
                        brand = line.brand,
                        liters = line.liters,
                        cost = line.cost
                    )
                }
            )
        }

        val body = CreateTransactionBody(
            account_id = accountId,
            date = s.date.ifBlank { currentIsoDate() },
            amount = s.amountText.replace(",", "."),
            nature = s.nature,
            name = s.name.trim(),
            notes = s.notes.ifBlank { null },
            currency = s.accounts.firstOrNull { it.id == accountId }?.currency ?: s.currency,
            category_id = s.selectedCategoryId,
            merchant_id = s.selectedMerchantId,
            tag_ids = emptyList(),
            latitude = latitude,
            longitude = longitude,
            fuel_log = fuelPayload
        )

        scope.launch {
            _state.value = s.copy(isSaving = true, error = null)
            runCatching {
                api.createTransaction(body)
            }.onSuccess { created ->
                if (s.invoiceBytes != null) {
                    runCatching {
                        api.uploadTransactionInvoicePhoto(
                            transactionId = created.id,
                            fileBytes = s.invoiceBytes,
                            fileName = s.invoiceFileName ?: "factura.jpg",
                            contentType = s.invoiceContentType ?: "image/jpeg"
                        )
                    }
                }
                _state.value = _state.value.copy(isSaving = false)
                onSaved()
            }.onFailure { e ->
                if (outbox != null && outbox.shouldQueue(e)) {
                    outbox.enqueueTransaction(body, "${body.name}: ${body.amount}")
                    _state.value = _state.value.copy(isSaving = false)
                    onSaved()
                    return@onFailure
                }
                _state.value = _state.value.copy(
                    isSaving = false,
                    error = e.describeForUser()
                )
            }
        }
    }

    fun saveTextItems(
        latitude: Double? = null,
        longitude: Double? = null,
        onSaved: () -> Unit
    ) {
        val s = _state.value
        val accountId = s.selectedAccountId
        if (accountId.isNullOrBlank()) {
            _state.value = s.copy(error = "Seleccioná una cuenta para registrar los movimientos")
            return
        }
        if (s.parsedItems.isEmpty()) {
            _state.value = s.copy(error = "No hay movimientos para guardar")
            return
        }

        val targetCurrency = s.accounts.firstOrNull { it.id == accountId }?.currency
        scope.launch {
            _state.value = s.copy(isSaving = true, error = null)
            var firstError: Throwable? = null

            for (item in s.parsedItems) {
                val body = CreateTransactionBody(
                    account_id = accountId,
                    date = item.date.ifBlank { currentIsoDate() },
                    amount = item.amountText.replace(",", "."),
                    nature = item.nature,
                    name = item.name.trim(),
                    notes = item.notes?.ifBlank { null },
                    currency = targetCurrency ?: item.currency,
                    category_id = item.categoryId,
                    merchant_id = item.merchantId,
                    tag_ids = emptyList(),
                    latitude = latitude,
                    longitude = longitude
                )
                runCatching { api.createTransaction(body) }.onFailure { e ->
                    if (outbox != null && outbox.shouldQueue(e)) {
                        outbox.enqueueTransaction(body, "${body.name}: ${body.amount}")
                    } else if (firstError == null) {
                        firstError = e
                    }
                }
            }

            if (firstError != null) {
                _state.value = _state.value.copy(
                    isSaving = false,
                    error = firstError?.describeForUser() ?: "No se pudieron guardar todos los movimientos"
                )
            } else {
                _state.value = _state.value.copy(isSaving = false)
                onSaved()
            }
        }
    }

    companion object {
        fun formatEditableAmount(amount: Double?, currency: String): String {
            if (amount == null || amount <= 0.0) return ""
            val isZeroDecimal = currency.equals("PYG", ignoreCase = true) ||
                currency.equals("GUARANI", ignoreCase = true)
            return if (isZeroDecimal) {
                amount.toLong().toString()
            } else {
                val asLong = amount.toLong()
                if (amount == asLong.toDouble()) asLong.toString() else amount.toString()
            }
        }
    }
}
