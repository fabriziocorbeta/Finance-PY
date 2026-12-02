module MerchantNormalization
  class InvoiceLearner
    FUEL_ITEM_KEYWORDS = %w[
      ALCOHOL NAFTA SUPER DIESEL GASOIL VPOWER V-POWER EVO FORMULA
      COMBUSTIBLE GLP ADITIVO KEROSENE FUEL
    ].freeze

    CARD_SUFFIX_REGEX = /\s+-\s+(?:DINELCO|AMEX|MASTERCARD|VISA|UENO|GNB|BANCO|ITAU|CONTINENTAL|BASA|CABAL|PANAL).*$/i

    Result = Struct.new(:merchant, :merchant_alias, :catalog_items, :invoice_data, :backfilled_count, keyword_init: true)

    def self.derive_pattern(description)
      return "" if description.blank?

      stripped = description.to_s
        .sub(CARD_SUFFIX_REGEX, "")
        .gsub(/[•*]+\d{4}\b/, "")
        .squish

      stripped.presence || description.to_s.squish
    end

    def learn!(transaction:, attachment: nil, invoice_data: nil)
      family = transaction.family
      raise ArgumentError, "Transaction must belong to a family" unless family

      data = invoice_data || extract_from_attachment(transaction, attachment)
      return nil if data.blank?

      merchant = upsert_merchant(family, data)
      return nil unless merchant

      catalog_items = upsert_catalog_items(family, merchant, data)
      primary_item = catalog_items.first
      alias_record = upsert_alias(family, merchant, transaction, primary_item)

      apply_to_transaction(transaction, merchant, alias_record, data, primary_item)
      backfilled = TransactionNormalizer.new(family: family).backfill_unmatched!(limit: 250)

      Result.new(
        merchant: merchant,
        merchant_alias: alias_record,
        catalog_items: catalog_items,
        invoice_data: data,
        backfilled_count: backfilled
      )
    end

    private

      def extract_from_attachment(transaction, attachment)
        att = attachment || transaction.attachments.first
        return nil unless att&.blob

        provider = Provider::Registry.get_provider(:openai)
        return nil unless provider

        response = provider.analyze_invoice(
          content: att.blob.download,
          content_type: att.blob.content_type,
          filename: att.blob.filename.to_s,
          family: transaction.family
        )
        return nil unless response.success?

        response.data
      end

      def upsert_merchant(family, data)
        tax_id = data[:tax_id].to_s.strip.presence
        legal_name = data[:legal_name].to_s.strip.presence
        commercial_name = data[:commercial_name].to_s.strip.presence
        fallback_name = data[:merchant].to_s.strip.presence

        display_name = commercial_name || fallback_name || legal_name
        return nil if display_name.blank? && tax_id.blank?

        merchant = find_existing_merchant(family, tax_id: tax_id, names: [ display_name, legal_name, commercial_name, fallback_name ])
        merchant ||= family.merchants.build(name: display_name || tax_id)

        merchant.commercial_name = commercial_name if merchant.commercial_name.blank? && commercial_name.present?
        merchant.legal_name = legal_name if merchant.legal_name.blank? && legal_name.present?
        merchant.tax_id = tax_id if merchant.tax_id.blank? && tax_id.present?
        merchant.save!
        merchant
      end

      def find_existing_merchant(family, tax_id:, names:)
        if tax_id.present?
          by_tax = family.merchants.find_by("LOWER(TRIM(tax_id)) = ?", tax_id.downcase)
          return by_tax if by_tax
        end

        normalized_candidates = names.compact.map { |n| TransactionNormalizer.normalize_text(n) }.reject(&:blank?).uniq
        return nil if normalized_candidates.empty?

        family.merchants.find do |m|
          [ m.name, m.commercial_name, m.legal_name ].compact.any? do |existing|
            normalized_candidates.include?(TransactionNormalizer.normalize_text(existing))
          end
        end
      end

      def upsert_catalog_items(family, merchant, data)
        currency = data[:currency].presence || family.primary_currency_code
        items = Array(data[:line_items])

        items.filter_map do |line|
          desc = line[:description].to_s.strip
          unit_price = line[:unit_price].to_d rescue 0.to_d
          next if desc.blank? || unit_price <= 0

          ci = family.merchant_catalog_items.find_or_initialize_by(
            merchant: merchant,
            commercial_item_name: desc
          )
          ci.unit_of_measure = line[:unit_of_measure].presence || infer_unit_of_measure(desc)
          ci.reference_unit_price = unit_price
          ci.currency = currency
          ci.effective_from = parse_effective_date(data[:date])
          ci.active = true
          ci.save!
          ci
        end
      end

      def upsert_alias(family, merchant, transaction, primary_item)
        raw_name = transaction.entry&.name.to_s
        pattern = self.class.derive_pattern(raw_name)
        return nil if pattern.blank?

        normalized_pattern = TransactionNormalizer.normalize_text(pattern)
        return nil if normalized_pattern.blank?

        alias_record = family.merchant_aliases.find_or_initialize_by(
          normalized_pattern: normalized_pattern,
          match_type: "contains"
        )
        if alias_record.new_record?
          alias_record.merchant = merchant
          alias_record.pattern = pattern
          alias_record.priority ||= 15
        end
        alias_record.default_category ||= transaction.category
        alias_record.default_catalog_item ||= primary_item if alias_record.merchant_id == merchant.id
        alias_record.active = true
        alias_record.save!
        alias_record
      end

      def apply_to_transaction(transaction, merchant, alias_record, data, primary_item)
        transaction.merchant = merchant unless transaction.locked?(:merchant_id)

        updated_extra = (transaction.extra.is_a?(Hash) ? transaction.extra.deep_dup : {})
        norm = (updated_extra["normalization"] || {}).merge(
          "status" => "matched",
          "needs_review" => false,
          "alias_id" => alias_record&.id,
          "match_type" => alias_record&.match_type || "invoice_ocr",
          "raw_description" => transaction.entry&.name,
          "legal_name" => merchant.legal_name,
          "commercial_name" => merchant.display_commercial_name,
          "tax_id" => merchant.tax_id,
          "invoice_number" => data[:invoice_number],
          "line_items" => data[:line_items],
          "confidence" => 1.0,
          "pipeline_stage" => "invoice_extraction"
        ).compact

        if primary_item.present? && Array(data[:line_items]).first.present?
          first_line = data[:line_items].first
          norm["catalog_item_id"] = primary_item.id
          norm["item_name"] = primary_item.commercial_item_name
          norm["unit_price"] = first_line[:unit_price].to_d.to_s("F") if first_line[:unit_price].present?
          norm["inferred_quantity"] = first_line[:quantity].to_d.to_s("F") if first_line[:quantity].present?
          norm["unit_of_measure"] = primary_item.unit_of_measure
          norm["estimated"] = false
        end

        updated_extra["normalization"] = norm
        transaction.update!(extra: updated_extra)
      end

      def infer_unit_of_measure(description)
        upper = ActiveSupport::Inflector.transliterate(description.to_s).upcase
        FUEL_ITEM_KEYWORDS.any? { |kw| upper.include?(kw) } ? "liter" : "unit"
      end

      def parse_effective_date(date_str)
        Date.parse(date_str.to_s)
      rescue ArgumentError, TypeError
        Date.current
      end
  end
end
