package py.com.cdco.financespy.screens

import io.ktor.client.HttpClient
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import py.com.cdco.financespy.ai.LocalAiAnalyzer
import py.com.cdco.financespy.api.FinancePyApi
import py.com.cdco.financespy.api.dto.AccountDto
import py.com.cdco.financespy.api.dto.AccountRefDto
import py.com.cdco.financespy.api.dto.AnalyzedInvoicePayloadDto
import py.com.cdco.financespy.api.dto.CategoryDto
import py.com.cdco.financespy.api.dto.CreateTransactionBody
import py.com.cdco.financespy.api.dto.InvoiceAnalysisResponseDto
import py.com.cdco.financespy.api.dto.MerchantCatalogItemDto
import py.com.cdco.financespy.api.dto.MerchantDto
import py.com.cdco.financespy.api.dto.ParsedTextTransactionsResponseDto
import py.com.cdco.financespy.api.dto.SuggestedAccountDto
import py.com.cdco.financespy.api.dto.SuggestedCategoryDto
import py.com.cdco.financespy.api.dto.SuggestedFuelLineDto
import py.com.cdco.financespy.api.dto.SuggestedFuelLogDto
import py.com.cdco.financespy.api.dto.SuggestedLineItemDto
import py.com.cdco.financespy.api.dto.SuggestedMerchantDto
import py.com.cdco.financespy.api.dto.TransactionDetailDto
import py.com.cdco.financespy.api.dto.TransactionSuggestionDto
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

private class QuickCaptureFakeApi : FinancePyApi(HttpClient()) {
    val createdBodies = mutableListOf<CreateTransactionBody>()
    var uploadedPhotoForTxId: String? = null

    override suspend fun fetchAllAccounts(): List<AccountDto> = listOf(
        AccountDto(
            id = "acc-itau",
            name = "Banco ITAU",
            balance_cents = 5_000_000L,
            cash_balance_cents = 5_000_000L,
            currency = "PYG",
            classification = "asset",
            account_type = "Depository",
            subtype = "checking",
            status = "active",
            updated_at = "2026-12-07"
        ),
        AccountDto(
            id = "acc-savings-locked",
            name = "Ahorro Programado",
            balance_cents = 2_000_000L,
            cash_balance_cents = 2_000_000L,
            currency = "PYG",
            classification = "asset",
            account_type = "Depository",
            subtype = "scheduled_savings",
            status = "active",
            updated_at = "2026-12-07"
        )
    )

    override suspend fun fetchCategories(): List<CategoryDto> = listOf(
        CategoryDto(id = "cat-food", name = "Comida", color = "#F97316", icon = "utensils"),
        CategoryDto(id = "cat-fuel", name = "Combustible", color = "#3B82F6", icon = "fuel")
    )

    override suspend fun fetchMerchants(): List<MerchantDto> = listOf(
        MerchantDto(
            id = "mer-petro",
            name = "Petrobras España",
            tax_id = "80099911-2",
            type = "FamilyMerchant",
            catalog_items = listOf(
                MerchantCatalogItemDto(
                    id = "ci-1",
                    name = "Nafta Podium",
                    unit_price = 10_000.0,
                    unit_of_measure = "liter",
                    currency = "PYG"
                ),
                MerchantCatalogItemDto(
                    id = "ci-2",
                    name = "Café Cortado",
                    unit_price = 15_000.0,
                    unit_of_measure = "unit",
                    currency = "PYG"
                )
            )
        )
    )

    override suspend fun analyzeInvoicePhoto(
        fileBytes: ByteArray,
        fileName: String,
        contentType: String
    ): InvoiceAnalysisResponseDto {
        return InvoiceAnalysisResponseDto(
            invoice = AnalyzedInvoicePayloadDto(
                merchant = "Petrobras",
                tax_id = "80099911-2",
                invoice_number = "001-001-0098765",
                amount = 250000.0,
                currency = "PYG",
                date = "2026-12-07"
            ),
            suggestion = TransactionSuggestionDto(
                name = "Petrobras España",
                amount = 250000.0,
                amount_cents = 250_000L,
                currency = "PYG",
                date = "2026-12-07",
                nature = "expense",
                notes = "Factura 001-001-0098765 · RUC 80099911-2",
                suggested_account = SuggestedAccountDto(id = "acc-itau", name = "Banco ITAU", currency = "PYG"),
                suggested_category = SuggestedCategoryDto(id = "cat-fuel", name = "Combustible", color = "#3B82F6"),
                suggested_merchant = SuggestedMerchantDto(id = "mer-petro", name = "Petrobras España"),
                suggested_fuel_log = SuggestedFuelLogDto(
                    fleet_vehicle_id = "veh-1",
                    vehicle_plate = "ABC123",
                    lines = listOf(SuggestedFuelLineDto(fuel_type = "nafta", brand = "Podium", liters = 28.5, cost = 250000.0))
                ),
                line_items = listOf(
                    SuggestedLineItemDto(description = "Nafta Podium", quantity = 25.0, unit_price = 9_400.0, total = 235_000.0),
                    SuggestedLineItemDto(description = "Café Cortado", quantity = 1.0, unit_price = 15_000.0, total = 15_000.0)
                )
            )
        )
    }

    override suspend fun parseTransactionsText(text: String): ParsedTextTransactionsResponseDto {
        return ParsedTextTransactionsResponseDto(
            items = listOf(
                TransactionSuggestionDto(
                    name = "Almuerzo",
                    amount = 25000.0,
                    amount_cents = 25_000L,
                    currency = "PYG",
                    date = "2026-12-07",
                    nature = "expense",
                    suggested_account = SuggestedAccountDto(id = "acc-itau", name = "Banco ITAU", currency = "PYG"),
                    suggested_category = SuggestedCategoryDto(id = "cat-food", name = "Comida", color = "#F97316")
                ),
                TransactionSuggestionDto(
                    name = "Uber",
                    amount = 12000.0,
                    amount_cents = 12_000L,
                    currency = "PYG",
                    date = "2026-12-07",
                    nature = "expense",
                    suggested_account = SuggestedAccountDto(id = "acc-itau", name = "Banco ITAU", currency = "PYG")
                )
            ),
            count = 2
        )
    }

    override suspend fun createTransaction(body: CreateTransactionBody): TransactionDetailDto {
        createdBodies += body
        return TransactionDetailDto(
            id = "tx-created-${createdBodies.size}",
            date = body.date,
            amount = body.amount,
            amount_cents = 250_000L,
            signed_amount_cents = -250_000L,
            currency = body.currency ?: "PYG",
            name = body.name,
            notes = body.notes,
            classification = body.nature,
            account = AccountRefDto(body.account_id, "Banco ITAU", "Depository"),
            created_at = "2026-12-07T00:00:00Z",
            updated_at = "2026-12-07T00:00:00Z"
        )
    }

    override suspend fun uploadTransactionInvoicePhoto(
        transactionId: String,
        fileBytes: ByteArray,
        fileName: String,
        contentType: String
    ): TransactionDetailDto {
        uploadedPhotoForTxId = transactionId
        return fetchTransactionStub(transactionId)
    }

    private fun fetchTransactionStub(id: String) = TransactionDetailDto(
        id = id,
        date = "2026-12-07",
        amount = "250000",
        amount_cents = 250_000L,
        signed_amount_cents = -250_000L,
        currency = "PYG",
        name = "Petrobras España",
        classification = "expense",
        account = AccountRefDto("acc-itau", "Banco ITAU", "Depository"),
        has_invoice_photo = true,
        created_at = "2026-12-07T00:00:00Z",
        updated_at = "2026-12-07T00:00:00Z"
    )
}

@OptIn(ExperimentalCoroutinesApi::class)
class QuickCaptureViewModelTest {
    private val testDispatcher = StandardTestDispatcher()

    @BeforeTest
    fun setUp() {
        Dispatchers.setMain(testDispatcher)
    }

    @AfterTest
    fun tearDown() {
        Dispatchers.resetMain()
    }

    @Test
    fun invoiceScanPopulatesSuggestionExcludesScheduledSavingsAndSavesWithAttachment() = runTest {
        val api = QuickCaptureFakeApi()
        val vm = QuickCaptureViewModel(this, api)
        advanceUntilIdle()

        // Excludes scheduled_savings from default transactional accounts
        assertEquals(1, vm.state.value.accounts.size)
        assertEquals("acc-itau", vm.state.value.accounts.first().id)

        vm.startInvoiceAnalysis(byteArrayOf(1, 2, 3), "ticket.jpg", "image/jpeg")
        advanceUntilIdle()

        val s = vm.state.value
        assertTrue(s.analysisCompleted)
        assertEquals("Petrobras España", s.name)
        assertEquals("250000", s.amountText)
        assertEquals("80099911-2", s.taxId)
        assertEquals("001-001-0098765", s.invoiceNumber)
        assertEquals("cat-fuel", s.selectedCategoryId)
        assertNotNull(s.suggestedFuelLog)

        var savedCallbackCalled = false
        vm.saveInvoice(latitude = -25.286, longitude = -57.647) {
            savedCallbackCalled = true
        }
        advanceUntilIdle()

        assertTrue(savedCallbackCalled)
        assertEquals(1, api.createdBodies.size)
        assertEquals("250000", api.createdBodies.first().amount)
        assertEquals("veh-1", api.createdBodies.first().fuel_log?.fleet_vehicle_id)
        assertEquals("tx-created-1", api.uploadedPhotoForTxId)
    }

    @Test
    fun textModeParsesMultipleMovementsAndSavesBatch() = runTest {
        val api = QuickCaptureFakeApi()
        val vm = QuickCaptureViewModel(this, api)
        advanceUntilIdle()

        vm.openTextMode("Almuerzo 25 mil + Uber 12k")
        vm.analyzeText()
        advanceUntilIdle()

        assertEquals(2, vm.state.value.parsedItems.size)
        assertEquals("25000", vm.state.value.parsedItems[0].amountText)
        assertEquals("12000", vm.state.value.parsedItems[1].amountText)

        var saved = false
        vm.saveTextItems { saved = true }
        advanceUntilIdle()

        assertTrue(saved)
        assertEquals(2, api.createdBodies.size)
        assertEquals("Almuerzo", api.createdBodies[0].name)
        assertEquals("Uber", api.createdBodies[1].name)
    }

    @Test
    fun editDetailsDraftTransfersPhotoAndFieldsToTransactionFormViewModel() = runTest {
        val api = QuickCaptureFakeApi()
        val quickVm = QuickCaptureViewModel(this, api)
        advanceUntilIdle()

        quickVm.startInvoiceAnalysis(byteArrayOf(9, 8, 7), "factura.jpg", "image/jpeg")
        advanceUntilIdle()

        val draft = quickVm.buildFormDraft()
        val formVm = TransactionFormViewModel(this, api, transactionId = null, initialDraft = draft)
        advanceUntilIdle()

        val formState = formVm.state.value
        assertEquals("Petrobras España", formState.name)
        assertEquals("250000", formState.amountText)
        assertEquals("cat-fuel", formState.categoryId)
        assertEquals("mer-petro", formState.merchantId)
        assertTrue(formState.isFuelLogEnabled)
        assertTrue(formState.hasNewInvoicePhoto)
        assertEquals("factura.jpg", formState.invoicePhotoName)

        // Manual item price selection on TransactionFormViewModel
        val coffeeItem = formState.merchants.first().catalog_items.last()
        formVm.toggleCatalogItem(coffeeItem)
        advanceUntilIdle()
        assertEquals("15000", formVm.state.value.amountText)
    }

    @Test
    fun togglingInvoiceLineItemsRecalculatesAmount() = runTest {
        val api = QuickCaptureFakeApi()
        val quickVm = QuickCaptureViewModel(this, api)
        advanceUntilIdle()

        quickVm.startInvoiceAnalysis(byteArrayOf(1, 2), "factura.jpg", "image/jpeg")
        advanceUntilIdle()

        assertEquals(2, quickVm.state.value.lineItems.size)
        assertEquals("250000", quickVm.state.value.amountText)

        // Deselect first item (235,000), leaving only Café Cortado (15,000)
        quickVm.toggleLineItem(0)
        assertEquals("15000", quickVm.state.value.amountText)
    }

    @Test
    fun localAiAnalyzerIsUsedWhenAvailableAndFallsBackToServerOnError() = runTest {
        val api = QuickCaptureFakeApi()
        var shouldThrow = false
        val fakeLocalAi = object : LocalAiAnalyzer {
            override fun isAvailable(): Boolean = true
            override suspend fun analyzeInvoice(
                imageBytes: ByteArray,
                contentType: String,
                accounts: List<AccountDto>,
                categories: List<CategoryDto>,
                merchants: List<MerchantDto>
            ): InvoiceAnalysisResponseDto {
                if (shouldThrow) throw RuntimeException("NPU busy")
                return InvoiceAnalysisResponseDto(
                    invoice = AnalyzedInvoicePayloadDto(merchant = "Oveja Negra Local", amount = 25000.0, currency = "PYG"),
                    suggestion = TransactionSuggestionDto(
                        name = "Oveja Negra Local",
                        amount = 25000.0,
                        amount_cents = 25_000L,
                        currency = "PYG",
                        date = "2026-12-08",
                        nature = "expense"
                    )
                )
            }

            override suspend fun parseTransactionsText(
                text: String,
                defaultCurrency: String,
                accounts: List<AccountDto>,
                categories: List<CategoryDto>,
                merchants: List<MerchantDto>
            ): ParsedTextTransactionsResponseDto = api.parseTransactionsText(text)
        }

        val quickVm = QuickCaptureViewModel(this, api, localAiAnalyzer = fakeLocalAi)
        advanceUntilIdle()

        quickVm.startInvoiceAnalysis(byteArrayOf(1, 2), "factura.jpg", "image/jpeg")
        advanceUntilIdle()
        assertEquals("Oveja Negra Local", quickVm.state.value.name)
        assertEquals("IA Local (LiteRT)", quickVm.state.value.analysisSourceLabel)

        // When local inference fails, falls back to server API transparently
        shouldThrow = true
        quickVm.startInvoiceAnalysis(byteArrayOf(1, 2), "factura.jpg", "image/jpeg")
        advanceUntilIdle()
        assertEquals("Petrobras España", quickVm.state.value.name)
        assertEquals("IA Servidor", quickVm.state.value.analysisSourceLabel)
    }

    @Test
    fun localAiTextParsingWorksAndFallsBackToServerOnError() = runTest {
        val api = QuickCaptureFakeApi()
        var shouldThrow = false
        val fakeLocalAi = object : LocalAiAnalyzer {
            override fun isAvailable(): Boolean = true
            override suspend fun analyzeInvoice(
                imageBytes: ByteArray,
                contentType: String,
                accounts: List<AccountDto>,
                categories: List<CategoryDto>,
                merchants: List<MerchantDto>
            ): InvoiceAnalysisResponseDto = error("unused")

            override suspend fun parseTransactionsText(
                text: String,
                defaultCurrency: String,
                accounts: List<AccountDto>,
                categories: List<CategoryDto>,
                merchants: List<MerchantDto>
            ): ParsedTextTransactionsResponseDto {
                if (shouldThrow) throw IllegalStateException("Local model unloaded")
                return ParsedTextTransactionsResponseDto(
                    items = listOf(
                        TransactionSuggestionDto(
                            name = "Café Local",
                            amount = 15000.0,
                            amount_cents = 15_000L,
                            currency = defaultCurrency,
                            date = "2026-12-08",
                            nature = "expense"
                        )
                    ),
                    count = 1
                )
            }
        }

        val quickVm = QuickCaptureViewModel(this, api, localAiAnalyzer = fakeLocalAi)
        advanceUntilIdle()
        quickVm.openTextMode("Café 15 mil")
        quickVm.analyzeText()
        advanceUntilIdle()

        assertEquals(1, quickVm.state.value.parsedItems.size)
        assertEquals("Café Local", quickVm.state.value.parsedItems.first().name)
        assertEquals("IA Local (LiteRT)", quickVm.state.value.analysisSourceLabel)

        shouldThrow = true
        quickVm.openTextMode("Almuerzo 25 mil + Uber 12k")
        quickVm.analyzeText()
        advanceUntilIdle()

        assertEquals(2, quickVm.state.value.parsedItems.size)
        assertEquals("IA Servidor", quickVm.state.value.analysisSourceLabel)
    }
}
