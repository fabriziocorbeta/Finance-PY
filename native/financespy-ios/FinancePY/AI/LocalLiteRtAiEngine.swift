import Foundation
#if canImport(LiteRTLM)
import LiteRTLM
#endif

actor LocalLiteRtAiEngine {
    static let shared = LocalLiteRtAiEngine()

    enum EngineError: LocalizedError {
        case sdkNotLinked
        case modelNotConfigured

        var errorDescription: String? {
            switch self {
            case .sdkNotLinked:
                return "LiteRTLM no está vinculado en el proyecto Xcode"
            case .modelNotConfigured:
                return "No hay ningún modelo LiteRT seleccionado"
            }
        }
    }

    func analyzeInvoice(
        imageData: Data,
        modelPath: String,
        backendMode: LocalAiBackendMode,
        accounts: [AccountEntity],
        categories: [CategoryRefDto],
        merchants: [MerchantRefDto]
    ) async throws -> InvoiceAnalysisResponseDto {
        #if canImport(LiteRTLM)
        let config = try EngineConfig(
            modelPath: modelPath,
            backend: backendMode == .cpu ? .cpu : .gpu
        )
        let engine = try LlmEngine(config: config)
        let systemPrompt = LocalAiResponseParser.buildInvoiceSystemPrompt(categories: categories)
        let prompt = "\(systemPrompt)\n\nExtract this receipt/invoice as valid JSON only."
        let rawOutput = try await engine.generate(prompt: prompt, imageData: imageData)
        return try LocalAiResponseParser.buildInvoiceResponse(
            rawOutput: rawOutput,
            accounts: accounts,
            categories: categories,
            merchants: merchants
        )
        #else
        throw EngineError.sdkNotLinked
        #endif
    }

    func parseTransactionsText(
        text: String,
        modelPath: String,
        backendMode: LocalAiBackendMode,
        defaultCurrency: String,
        accounts: [AccountEntity],
        categories: [CategoryRefDto],
        merchants: [MerchantRefDto]
    ) async throws -> ParsedTextTransactionsResponseDto {
        #if canImport(LiteRTLM)
        let config = try EngineConfig(
            modelPath: modelPath,
            backend: backendMode == .cpu ? .cpu : .gpu
        )
        let engine = try LlmEngine(config: config)
        let systemPrompt = LocalAiResponseParser.buildTextSystemPrompt(
            defaultCurrency: defaultCurrency,
            categories: categories
        )
        let prompt = "\(systemPrompt)\n\nExtract movements JSON for:\n\(text)"
        let rawOutput = try await engine.generate(prompt: prompt)
        return LocalAiResponseParser.buildTextResponse(
            rawOutput: rawOutput,
            defaultCurrency: defaultCurrency,
            accounts: accounts,
            categories: categories,
            merchants: merchants
        )
        #else
        throw EngineError.sdkNotLinked
        #endif
    }
}
