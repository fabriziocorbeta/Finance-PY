import SwiftUI
import SwiftData
import PhotosUI
import UIKit

enum QuickCaptureMode: Identifiable {
    case invoice
    case text

    var id: String {
        switch self {
        case .invoice: return "invoice"
        case .text: return "text"
        }
    }
}

struct QuickCaptureSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var syncEngine: SyncEngine
    let mode: QuickCaptureMode

    @Query(sort: \AccountEntity.name) private var accounts: [AccountEntity]
    @ObservedObject private var localAiPrefs = LocalAiPreferences.shared

    @State private var categories: [CategoryRefDto] = []
    @State private var merchants: [MerchantRefDto] = []

    // Invoice capture state
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var showCamera = false
    @State private var imageData: Data? = nil
    @State private var isAnalyzing = false
    @State private var analysisSourceLabel: String? = nil
    @State private var invoiceMetaBadges: [String] = []
    @State private var lineItems: [SuggestedLineItemDto] = []

    // Editable transaction fields
    @State private var selectedAccountId: String = ""
    @State private var merchantName: String = ""
    @State private var selectedMerchantId: String = ""
    @State private var amountText: String = ""
    @State private var nature: String = "expense"
    @State private var selectedCategoryId: String = ""
    @State private var date: Date = Date()
    @State private var notes: String = ""

    // Text capture state
    @State private var rawText: String = ""
    @State private var textSuggestions: [EditableTextItem] = []

    @State private var isSaving = false
    @State private var errorMessage: String? = nil

    struct EditableTextItem: Identifiable {
        let id = UUID()
        var included: Bool = true
        var name: String
        var amountText: String
        var nature: String
        var accountId: String
        var categoryId: String
        var merchantId: String
        var dateString: String
        var notes: String
    }

    var body: some View {
        NavigationStack {
            Group {
                switch mode {
                case .invoice:
                    invoiceBody
                case .text:
                    textBody
                }
            }
            .navigationTitle(mode == .invoice ? "Escanear factura con IA" : "Carga rápida con IA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .task {
                if selectedAccountId.isEmpty, let first = accounts.first {
                    selectedAccountId = first.id
                }
                async let cats = try? FinancePyApi.shared.fetchCategories()
                async let merchs = try? FinancePyApi.shared.fetchMerchants()
                categories = (await cats) ?? []
                merchants = (await merchs) ?? []
            }
            .onChange(of: selectedPhotoItem) { _, newItem in
                guard let newItem else { return }
                Task {
                    if let data = try? await newItem.loadTransferable(type: Data.self) {
                        await analyzeImageData(data)
                    }
                }
            }
            .sheet(isPresented: $showCamera) {
                QuickCameraPicker { uiImage in
                    if let data = uiImage.jpegData(compressionQuality: 0.82) {
                        Task { await analyzeImageData(data) }
                    }
                }
            }
        }
    }

    private var invoiceBody: some View {
        Form {
            Section {
                if let imageData, let uiImage = UIImage(data: imageData) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity, maxHeight: 160)
                        .clipped()
                        .cornerRadius(10)
                }

                HStack {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button {
                            showCamera = true
                        } label: {
                            Label("Tomar foto", systemImage: "camera")
                        }
                        .buttonStyle(.borderedProminent)
                    }

                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        Label(imageData == nil ? "Galería" : "Cambiar foto", systemImage: "photo")
                    }
                    .buttonStyle(.bordered)
                }

                if isAnalyzing {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Analizando factura...")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }

                if let source = analysisSourceLabel {
                    HStack(spacing: 6) {
                        Label(source, systemImage: source.contains("Local") ? "cpu" : "icloud")
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.accentColor.opacity(0.14))
                            .cornerRadius(6)
                        ForEach(invoiceMetaBadges, id: \.self) { badge in
                            Text(badge)
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(Color.secondary.opacity(0.14))
                                .cornerRadius(6)
                        }
                    }
                }
            }

            if !lineItems.isEmpty {
                Section(header: Text("Ítems detectados (tocar para usar precio)")) {
                    ForEach(lineItems) { item in
                        Button {
                            if let price = item.total ?? item.unitPrice, price > 0 {
                                amountText = String(Int(price.rounded()))
                            }
                            if merchantName.isEmpty {
                                merchantName = item.description
                            }
                        } label: {
                            HStack {
                                Text(item.description)
                                    .foregroundColor(.primary)
                                Spacer()
                                if let val = item.total ?? item.unitPrice {
                                    Text("\(Int(val.rounded())) \(item.currency ?? "PYG")")
                                        .fontWeight(.semibold)
                                        .foregroundColor(.accentColor)
                                }
                            }
                        }
                    }
                }
            }

            if !merchants.isEmpty {
                Section(header: Text("Comercios frecuentes")) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(merchants.prefix(12), id: \.id) { merchant in
                                Button {
                                    selectedMerchantId = merchant.id
                                    merchantName = merchant.name
                                } label: {
                                    Text(merchant.name)
                                        .font(.caption)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(selectedMerchantId == merchant.id ? Color.accentColor : Color(.tertiarySystemFill))
                                        .foregroundColor(selectedMerchantId == merchant.id ? .white : .primary)
                                        .cornerRadius(14)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            Section(header: Text("Detalles del movimiento")) {
                Picker("Cuenta", selection: $selectedAccountId) {
                    ForEach(accounts) { account in
                        Text("\(account.name) (\(account.currency))").tag(account.id)
                    }
                }

                TextField("Comercio / Descripción", text: $merchantName)

                HStack {
                    TextField("Monto", text: $amountText)
                        .keyboardType(.decimalPad)
                    Picker("Tipo", selection: $nature) {
                        Text("Gasto").tag("expense")
                        Text("Ingreso").tag("income")
                    }
                    .pickerStyle(.segmented)
                }

                Picker("Categoría", selection: $selectedCategoryId) {
                    Text("Sin categoría").tag("")
                    ForEach(categories, id: \.id) { cat in
                        Text(cat.name).tag(cat.id)
                    }
                }

                DatePicker("Fecha", selection: $date, displayedComponents: .date)
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .foregroundColor(.red)
                        .font(.caption)
                }
            }

            Section {
                Button {
                    Task { await saveSingleInvoiceTransaction() }
                } label: {
                    if isSaving {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Text("Guardar movimiento")
                            .frame(maxWidth: .infinity)
                            .fontWeight(.semibold)
                    }
                }
                .disabled(isSaving || isAnalyzing || amountText.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private var textBody: some View {
        Form {
            Section(header: Text("Ej: Almuerzo 25 mil + Uber 12k")) {
                TextEditor(text: $rawText)
                    .frame(minHeight: 90)

                Button {
                    Task { await analyzeTextInput() }
                } label: {
                    if isAnalyzing {
                        HStack {
                            ProgressView()
                            Text("Procesando...")
                        }
                    } else {
                        Label("Analizar con IA", systemImage: "sparkles")
                    }
                }
                .disabled(isAnalyzing || rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if let source = analysisSourceLabel {
                    Text("Motor: \(source)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            if !textSuggestions.isEmpty {
                Section(header: Text("Movimientos detectados (\(textSuggestions.count))")) {
                    ForEach($textSuggestions) { $item in
                        VStack(alignment: .leading, spacing: 6) {
                            Toggle(isOn: $item.included) {
                                TextField("Descripción", text: $item.name)
                                    .fontWeight(.semibold)
                            }
                            HStack {
                                TextField("Monto", text: $item.amountText)
                                    .keyboardType(.decimalPad)
                                Picker("", selection: $item.nature) {
                                    Text("Gasto").tag("expense")
                                    Text("Ingreso").tag("income")
                                }
                                .pickerStyle(.segmented)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section {
                    Button {
                        Task { await saveTextBatch() }
                    } label: {
                        if isSaving {
                            ProgressView().frame(maxWidth: .infinity)
                        } else {
                            let count = textSuggestions.filter(\.included).count
                            Text("Guardar \(count) movimiento(s)")
                                .frame(maxWidth: .infinity)
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(isSaving || textSuggestions.filter(\.included).isEmpty)
                }
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .foregroundColor(.red)
                        .font(.caption)
                }
            }
        }
    }

    private func analyzeImageData(_ data: Data) async {
        imageData = data
        isAnalyzing = true
        errorMessage = nil
        analysisSourceLabel = nil

        let state = localAiPrefs.state
        var response: InvoiceAnalysisResponseDto? = nil

        if state.enabled, state.isSdkLinked, let modelPath = state.modelPath {
            do {
                response = try await LocalLiteRtAiEngine.shared.analyzeInvoice(
                    imageData: data,
                    modelPath: modelPath,
                    backendMode: state.backendMode,
                    accounts: accounts,
                    categories: categories,
                    merchants: merchants
                )
                analysisSourceLabel = "IA Local (LiteRT)"
            } catch {
                // Automatic fallback to server API
            }
        }

        if response == nil {
            do {
                response = try await FinancePyApi.shared.analyzeInvoice(imageData: data)
                analysisSourceLabel = "IA Servidor"
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        if let res = response {
            let s = res.suggestion
            merchantName = s.suggestedMerchant?.name ?? s.name
            selectedMerchantId = s.suggestedMerchant?.id ?? ""
            if let amt = s.amount, amt > 0 {
                amountText = String(Int(amt.rounded()))
            }
            nature = s.nature ?? "expense"
            if let accId = s.suggestedAccount?.id { selectedAccountId = accId }
            if let catId = s.suggestedCategory?.id { selectedCategoryId = catId }
            if let rawDate = s.date {
                let df = DateFormatter()
                df.dateFormat = "yyyy-MM-dd"
                if let parsed = df.date(from: rawDate) { date = parsed }
            }
            notes = s.notes ?? ""
            lineItems = s.lineItems ?? []
            invoiceMetaBadges = [
                res.invoice.taxId.map { "RUC \($0)" },
                res.invoice.invoiceNumber.map { "Fact. \($0)" }
            ].compactMap { $0 }
        }

        isAnalyzing = false
    }

    private func analyzeTextInput() async {
        isAnalyzing = true
        errorMessage = nil
        analysisSourceLabel = nil

        let defaultCurrency = accounts.first?.currency ?? "PYG"
        let state = localAiPrefs.state
        var response: ParsedTextTransactionsResponseDto? = nil

        if state.enabled, state.isSdkLinked, let modelPath = state.modelPath {
            do {
                response = try await LocalLiteRtAiEngine.shared.parseTransactionsText(
                    text: rawText,
                    modelPath: modelPath,
                    backendMode: state.backendMode,
                    defaultCurrency: defaultCurrency,
                    accounts: accounts,
                    categories: categories,
                    merchants: merchants
                )
                analysisSourceLabel = "IA Local (LiteRT)"
            } catch {
                // Automatic fallback to server API
            }
        }

        if response == nil {
            do {
                response = try await FinancePyApi.shared.parseTransactionsText(text: rawText)
                analysisSourceLabel = "IA Servidor"
            } catch {
                errorMessage = error.localizedDescription
            }
        }

        if let res = response {
            let fallbackAccId = accounts.first?.id ?? ""
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd"
            let today = df.string(from: Date())
            textSuggestions = res.items.map { item in
                EditableTextItem(
                    name: item.name,
                    amountText: item.amount.map { String(Int($0.rounded())) } ?? "",
                    nature: item.nature ?? "expense",
                    accountId: item.suggestedAccount?.id ?? fallbackAccId,
                    categoryId: item.suggestedCategory?.id ?? "",
                    merchantId: item.suggestedMerchant?.id ?? "",
                    dateString: item.date ?? today,
                    notes: item.notes ?? ""
                )
            }
        }

        isAnalyzing = false
    }

    private func saveSingleInvoiceTransaction() async {
        guard !selectedAccountId.isEmpty else {
            errorMessage = "Seleccioná una cuenta"
            return
        }
        isSaving = true
        errorMessage = nil
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        let body = CreateTransactionBody(
            accountId: selectedAccountId,
            date: df.string(from: date),
            amount: amountText.trimmingCharacters(in: .whitespaces),
            nature: nature,
            name: merchantName.isEmpty ? "Factura" : merchantName,
            notes: notes.isEmpty ? nil : notes,
            currency: accounts.first(where: { $0.id == selectedAccountId })?.currency,
            categoryId: selectedCategoryId.isEmpty ? nil : selectedCategoryId,
            merchantId: selectedMerchantId.isEmpty ? nil : selectedMerchantId,
            tagIds: nil,
            latitude: nil,
            longitude: nil,
            fuelLog: nil
        )
        do {
            let created = try await FinancePyApi.shared.createTransaction(body: body)
            if let imageData {
                _ = try? await FinancePyApi.shared.uploadTransactionInvoicePhoto(
                    transactionId: created.id,
                    fileData: imageData,
                    fileName: "factura.jpg"
                )
            }
            _ = await syncEngine.syncAll()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }

    private func saveTextBatch() async {
        isSaving = true
        errorMessage = nil
        do {
            for item in textSuggestions where item.included {
                guard !item.accountId.isEmpty else { continue }
                let body = CreateTransactionBody(
                    accountId: item.accountId,
                    date: item.dateString,
                    amount: item.amountText.trimmingCharacters(in: .whitespaces),
                    nature: item.nature,
                    name: item.name,
                    notes: item.notes.isEmpty ? nil : item.notes,
                    currency: accounts.first(where: { $0.id == item.accountId })?.currency,
                    categoryId: item.categoryId.isEmpty ? nil : item.categoryId,
                    merchantId: item.merchantId.isEmpty ? nil : item.merchantId,
                    tagIds: nil,
                    latitude: nil,
                    longitude: nil,
                    fuelLog: nil
                )
                _ = try await FinancePyApi.shared.createTransaction(body: body)
            }
            _ = await syncEngine.syncAll()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }
}

private struct QuickCameraPicker: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    let onImage: (UIImage) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: QuickCameraPicker
        init(parent: QuickCameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage {
                parent.onImage(img)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
