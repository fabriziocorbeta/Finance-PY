import Foundation

enum LocalAiResponseParser {
    static func buildInvoiceResponse(
        rawOutput: String,
        accounts: [AccountEntity],
        categories: [CategoryRefDto],
        merchants: [MerchantRefDto]
    ) throws -> InvoiceAnalysisResponseDto {
        let obj = parseJsonObject(rawOutput)
        let currency = normalizeCurrency(stringValue(obj["currency"]), defaultCurrency: "PYG")
        let rawAmount = amountValue(obj["amount"], currency: currency) ?? amountValue(obj["total"], currency: currency)
        let merchantName = stringValue(obj["commercial_name"])
            ?? stringValue(obj["merchant"])
            ?? stringValue(obj["legal_name"])

        if rawAmount == nil && (merchantName?.isEmpty ?? true) {
            throw NSError(
                domain: "LocalLiteRtAiEngine",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "El modelo local no pudo extraer comercio ni monto de la factura"]
            )
        }

        let taxId = stringValue(obj["tax_id"])
        let invoiceNumber = stringValue(obj["invoice_number"])
        let date = normalizeDate(stringValue(obj["date"]))
        let direction = stringValue(obj["direction"])?.lowercased() == "income" ? "income" : "expense"
        let paymentMethod = stringValue(obj["payment_method"])?.lowercased()
        let lineItems = extractLineItems(obj["line_items"], currency: currency)

        let matchedMerchant = matchMerchant(
            taxId: taxId,
            names: [merchantName, stringValue(obj["legal_name"])].compactMap { $0 },
            merchants: merchants
        )
        let matchedCategory = matchCategory(
            explicitName: stringValue(obj["category_name"]) ?? stringValue(obj["category"]),
            merchantLabel: merchantName ?? "",
            itemsText: lineItems.map(\.description).joined(separator: " "),
            categories: categories
        )
        let matchedAccount = matchAccount(paymentMethod: paymentMethod, currency: currency, accounts: accounts)

        let displayMerchant = matchedMerchant?.name ?? merchantName ?? "Factura"
        let notesParts = [
            invoiceNumber.map { "Factura \($0)" },
            taxId.map { "RUC \($0)" }
        ].compactMap { $0 }
        let notes = notesParts.isEmpty ? nil : notesParts.joined(separator: " · ")

        return InvoiceAnalysisResponseDto(
            invoice: AnalyzedInvoicePayloadDto(
                merchant: merchantName,
                legalName: stringValue(obj["legal_name"]),
                commercialName: stringValue(obj["commercial_name"]) ?? merchantName,
                date: date,
                amount: rawAmount,
                currency: currency,
                invoiceNumber: invoiceNumber,
                taxId: taxId,
                paymentMethod: paymentMethod,
                direction: direction,
                summary: stringValue(obj["summary"])
            ),
            suggestion: TransactionSuggestionDto(
                name: displayMerchant,
                amount: rawAmount,
                amountCents: toAmountCents(rawAmount, currency: currency),
                currency: currency,
                date: date,
                nature: direction,
                notes: notes,
                paymentMethod: paymentMethod,
                suggestedAccount: matchedAccount.map {
                    SuggestedAccountDto(id: $0.id, name: $0.name, accountType: $0.accountType, currency: $0.currency)
                },
                suggestedCategory: matchedCategory.map {
                    SuggestedCategoryDto(id: $0.id, name: $0.name, color: $0.color, icon: $0.icon)
                },
                suggestedMerchant: matchedMerchant.map {
                    SuggestedMerchantDto(id: $0.id, name: $0.name)
                },
                lineItems: lineItems
            )
        )
    }

    static func buildTextResponse(
        rawOutput: String,
        defaultCurrency: String,
        accounts: [AccountEntity],
        categories: [CategoryRefDto],
        merchants: [MerchantRefDto]
    ) -> ParsedTextTransactionsResponseDto {
        let obj = parseJsonObject(rawOutput)
        let rawItems = obj["items"] as? [[String: Any]] ?? []
        let suggestions: [TransactionSuggestionDto] = rawItems.compactMap { itemObj in
            let currency = normalizeCurrency(stringValue(itemObj["currency"]), defaultCurrency: defaultCurrency)
            guard let amount = amountValue(itemObj["amount"], currency: currency), amount > 0 else {
                return nil
            }
            guard let name = stringValue(itemObj["name"]) ?? stringValue(itemObj["merchant"]) else {
                return nil
            }
            let direction = stringValue(itemObj["direction"])?.lowercased() == "income" ? "income" : "expense"
            let paymentMethod = stringValue(itemObj["payment_method"])?.lowercased()
            let notes = stringValue(itemObj["notes"])

            let matchedMerchant = matchMerchant(
                taxId: nil,
                names: [stringValue(itemObj["merchant"]), name].compactMap { $0 },
                merchants: merchants
            )
            let matchedCategory = matchCategory(
                explicitName: stringValue(itemObj["category_name"]) ?? stringValue(itemObj["category"]),
                merchantLabel: name,
                itemsText: notes ?? "",
                categories: categories
            )
            let matchedAccount = matchAccount(paymentMethod: paymentMethod, currency: currency, accounts: accounts)

            return TransactionSuggestionDto(
                name: name,
                amount: amount,
                amountCents: toAmountCents(amount, currency: currency),
                currency: currency,
                date: normalizeDate(stringValue(itemObj["date"])),
                nature: direction,
                notes: notes,
                paymentMethod: paymentMethod,
                suggestedAccount: matchedAccount.map {
                    SuggestedAccountDto(id: $0.id, name: $0.name, accountType: $0.accountType, currency: $0.currency)
                },
                suggestedCategory: matchedCategory.map {
                    SuggestedCategoryDto(id: $0.id, name: $0.name, color: $0.color, icon: $0.icon)
                },
                suggestedMerchant: matchedMerchant.map {
                    SuggestedMerchantDto(id: $0.id, name: $0.name)
                },
                lineItems: nil
            )
        }

        return ParsedTextTransactionsResponseDto(items: suggestions, count: suggestions.count)
    }

    static func parseJsonObject(_ raw: String) -> [String: Any] {
        var stripped = raw
            .replacingOccurrences(of: "(?is)<think>.*?</think>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "(?i)```json\\s*", with: "", options: .regularExpression)
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if let start = stripped.firstIndex(of: "{"),
           let end = stripped.lastIndex(of: "}"),
           end > start {
            stripped = String(stripped[start...end])
        }

        if let data = stripped.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }

        return recoverTruncatedObject(stripped)
    }

    private static func recoverTruncatedObject(_ text: String) -> [String: Any] {
        var map: [String: Any] = [:]
        let keys = [
            "merchant", "legal_name", "commercial_name", "date", "currency",
            "invoice_number", "tax_id", "payment_method", "direction", "category_name", "summary"
        ]
        for key in keys {
            let pattern = "\"\(key)\"\\s*:\\s*\"((?:\\\\.|[^\"\\\\])*)\""
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let range = Range(match.range(at: 1), in: text) {
                map[key] = String(text[range]).replacingOccurrences(of: "\\\"", with: "\"")
            }
        }
        let amtPattern = "\"amount\"\\s*:\\s*(-?\\d+(?:[.,]\\d+)?|\"(?:\\\\.|[^\"\\\\])*\")"
        if let regex = try? NSRegularExpression(pattern: amtPattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text) {
            map["amount"] = String(text[range]).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        return map
    }

    private static func extractLineItems(_ value: Any?, currency: String) -> [SuggestedLineItemDto] {
        guard let arr = value as? [[String: Any]] else { return [] }
        return arr.compactMap { obj in
            guard let desc = stringValue(obj["description"]) ?? stringValue(obj["name"]) else { return nil }
            let rawQty = (obj["quantity"] as? NSNumber)?.doubleValue
            let qty = (rawQty ?? 0) > 0 ? rawQty! : 1.0
            let total = amountValue(obj["total"], currency: currency)
            var unitPrice = amountValue(obj["unit_price"], currency: currency)
            if (unitPrice ?? 0) <= 0, let total, total > 0 {
                unitPrice = total / qty
            }
            let resolvedTotal = total ?? unitPrice.map { $0 * qty }
            return SuggestedLineItemDto(
                description: desc,
                quantity: qty,
                unitPrice: unitPrice,
                unitOfMeasure: stringValue(obj["unit_of_measure"]) ?? "unit",
                total: resolvedTotal,
                currency: currency
            )
        }
    }

    private static func matchMerchant(taxId: String?, names: [String], merchants: [MerchantRefDto]) -> MerchantRefDto? {
        if let cleanTax = taxId?.trimmingCharacters(in: .whitespacesAndNewlines), !cleanTax.isEmpty {
            if let found = merchants.first(where: { $0.taxId?.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(cleanTax) == .orderedSame }) {
                return found
            }
        }
        let targets = Set(names.map(normalizeText).filter { !$0.isEmpty })
        guard !targets.isEmpty else { return nil }
        return merchants.first { merchant in
            let mNames = [merchant.name, merchant.commercialName, merchant.legalName].compactMap { $0 }.map(normalizeText)
            return mNames.contains { mName in
                targets.contains(mName) || targets.contains(where: { mName.contains($0) || $0.contains(mName) })
            }
        }
    }

    private static func matchCategory(
        explicitName: String?,
        merchantLabel: String,
        itemsText: String,
        categories: [CategoryRefDto]
    ) -> CategoryRefDto? {
        if let explicitName = explicitName?.trimmingCharacters(in: .whitespacesAndNewlines), !explicitName.isEmpty {
            let target = normalizeText(explicitName)
            if let exact = categories.first(where: { normalizeText($0.name) == target }) {
                return exact
            }
            if let partial = categories.first(where: {
                let norm = normalizeText($0.name)
                return norm.contains(target) || target.contains(norm)
            }) {
                return partial
            }
        }
        let haystack = normalizeText("\(merchantLabel) \(itemsText)")
        let keywordMap: [([String], [String])] = [
            (["superseis", "stock", "biggie", "supermercado", "despensa"], ["supermercado", "despensa", "compras"]),
            (["petrobras", "copetrol", "puma", "shell", "petropar", "nafta", "diesel"], ["combustible", "nafta", "transporte"]),
            (["farmacia", "punto farma", "farmaoliva", "farmacenter"], ["salud", "farmacia"]),
            (["uber", "bolt", "muv"], ["transporte", "uber"]),
            (["cafeteria", "cafe", "merienda", "medialuna", "panaderia", "restaurante", "almuerzo", "oveja negra"], ["merienda", "cafe", "comida", "restaurante"])
        ]
        for (kws, catNames) in keywordMap where kws.contains(where: { haystack.contains($0) }) {
            if let match = categories.first(where: { cat in
                let cn = normalizeText(cat.name)
                return catNames.contains(where: { cn.contains($0) })
            }) {
                return match
            }
        }
        return nil
    }

    private static func matchAccount(paymentMethod: String?, currency: String, accounts: [AccountEntity]) -> AccountEntity? {
        guard !accounts.isEmpty else { return nil }
        if paymentMethod == "cash" || paymentMethod == "contado" {
            if let cash = accounts.first(where: {
                $0.name.localizedCaseInsensitiveContains("efectivo") || $0.name.localizedCaseInsensitiveContains("caja")
            }) {
                return cash
            }
        }
        if paymentMethod == "card" {
            if let card = accounts.first(where: {
                $0.accountType.caseInsensitiveCompare("credit_card") == .orderedSame ||
                $0.accountType.caseInsensitiveCompare("CreditCard") == .orderedSame ||
                $0.name.localizedCaseInsensitiveContains("tarjeta")
            }) {
                return card
            }
        }
        return accounts.first(where: { $0.currency.caseInsensitiveCompare(currency) == .orderedSame }) ?? accounts.first
    }

    private static func stringValue(_ value: Any?) -> String? {
        if let str = value as? String {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            return (!trimmed.isEmpty && trimmed.caseInsensitiveCompare("null") != .orderedSame) ? trimmed : nil
        }
        return nil
    }

    static func amountValue(_ value: Any?, currency: String) -> Double? {
        if let num = value as? NSNumber {
            return num.doubleValue
        }
        guard let raw = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              raw.caseInsensitiveCompare("null") != .orderedSame else {
            return nil
        }

        if currency.caseInsensitiveCompare("PYG") == .orderedSame {
            if raw.range(of: "^-?\\d+[.,]\\d{1,2}$", options: .regularExpression) != nil {
                return Double(raw.replacingOccurrences(of: ",", with: "."))
            }
            let digits = raw.replacingOccurrences(of: "[^0-9]", with: "", options: .regularExpression)
            return Double(digits)
        }

        let cleaned = raw.replacingOccurrences(of: "[^0-9.,-]", with: "", options: .regularExpression)
        if cleaned.contains(".") && cleaned.contains(",") {
            if let commaIdx = cleaned.lastIndex(of: ","), let dotIdx = cleaned.lastIndex(of: "."), commaIdx > dotIdx {
                return Double(cleaned.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: "."))
            }
            return Double(cleaned.replacingOccurrences(of: ",", with: ""))
        }
        if cleaned.contains(",") {
            return Double(cleaned.replacingOccurrences(of: ",", with: "."))
        }
        return Double(cleaned)
    }

    private static func normalizeCurrency(_ raw: String?, defaultCurrency: String) -> String {
        let code = raw?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
        if code.isEmpty || ["GS", "GS.", "G$", "GUARANI", "GUARANIES", "₲"].contains(code) {
            return defaultCurrency.uppercased()
        }
        if ["US$", "U$S", "DOLAR", "DOLARES", "USD"].contains(code) {
            return "USD"
        }
        if ["R$", "REAL", "REALES", "BRL"].contains(code) {
            return "BRL"
        }
        return code.count == 3 ? code : defaultCurrency.uppercased()
    }

    private static func normalizeDate(_ raw: String?) -> String {
        let clean = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if clean.range(of: "^\\d{4}-\\d{2}-\\d{2}$", options: .regularExpression) != nil {
            return clean
        }
        if let regex = try? NSRegularExpression(pattern: "(\\d{2})/(\\d{2})/(\\d{4})"),
           let match = regex.firstMatch(in: clean, range: NSRange(clean.startIndex..., in: clean)),
           let d = Range(match.range(at: 1), in: clean),
           let m = Range(match.range(at: 2), in: clean),
           let y = Range(match.range(at: 3), in: clean) {
            return "\(clean[y])-\(clean[m])-\(clean[d])"
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    private static func normalizeText(_ text: String) -> String {
        text.folding(options: .diacriticInsensitive, locale: .current)
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9\\s]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func toAmountCents(_ amount: Double?, currency: String) -> Int64 {
        guard let amount else { return 0 }
        if currency.caseInsensitiveCompare("PYG") == .orderedSame {
            return Int64(abs(amount))
        }
        return Int64(abs(amount) * 100.0)
    }

    static func buildInvoiceSystemPrompt(categories: [CategoryRefDto]) -> String {
        let catNames = categories.prefix(40).map(\.name).joined(separator: ", ")
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: Date())
        return """
        You extract Paraguayan and international invoice/receipt data and respond ONLY with a single valid JSON object (no markdown, no explanation).
        Today's date is \(today).
        Available categories: \(catNames)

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
        """
    }

    static func buildTextSystemPrompt(defaultCurrency: String, categories: [CategoryRefDto]) -> String {
        let catNames = categories.prefix(40).map(\.name).joined(separator: ", ")
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: Date())
        return """
        Extract one or multiple financial transactions from casual Spanish/Paraguayan text and respond ONLY with valid JSON.
        Today's date is \(today). Default currency is \(defaultCurrency).
        Available categories: \(catNames)

        Return:
        {"items":[{"name":"Almuerzo","merchant":"Almuerzo","amount":25000,"currency":"\(defaultCurrency)","date":"\(today)","direction":"expense","category_name":"Comida","payment_method":null,"notes":null}]}

        Rules:
        - Split combined inputs (e.g. "Almuerzo 25 mil + Uber 12k" -> 2 items).
        - Convert "25 mil"/"25k" -> 25000, "1,5 millones" -> 1500000.
        - Use "income" only for money received; otherwise "expense".
        """
    }
}
