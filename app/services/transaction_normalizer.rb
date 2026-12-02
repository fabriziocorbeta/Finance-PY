class TransactionNormalizer
  CACHE_TTL = 1.hour
  CACHE_VERSION = "v1".freeze

  MATCH_TYPE_RANK = {
    "exact" => 0,
    "prefix" => 1,
    "contains" => 2,
    "regex" => 3
  }.freeze

  Result = Struct.new(
    :matched,
    :merchant_id,
    :category_id,
    :alias_id,
    :normalization_payload,
    keyword_init: true
  ) do
    def matched?
      matched == true
    end
  end

  AliasEntry = Struct.new(
    :id,
    :family_id,
    :merchant_id,
    :default_category_id,
    :pattern,
    :normalized_pattern,
    :match_type,
    :priority,
    :merchant_name,
    :legal_name,
    :commercial_name,
    :tax_id,
    :catalog_item,
    keyword_init: true
  )

  def self.normalize_text(text)
    return "" if text.blank?

    ActiveSupport::Inflector.transliterate(text.to_s)
      .downcase
      .gsub(/[^a-z0-9\s]/, " ")
      .gsub(/\s+/, " ")
      .strip
  end

  def self.cache_key(family_id = nil)
    scope_key = family_id.present? ? "family:#{family_id}" : "global"
    "transaction_normalizer:aliases:#{CACHE_VERSION}:#{scope_key}"
  end

  def self.clear_cache(family_id = nil)
    Rails.cache.delete(cache_key(family_id))
  end

  def initialize(family: nil)
    @family = family
    @family_id = family.is_a?(Family) ? family.id : family
  end

  def resolve(description:, amount: nil, currency: nil)
    raw_description = description.to_s.strip
    normalized_description = self.class.normalize_text(raw_description)

    if normalized_description.blank?
      return unmatched_result(raw_description, normalized_description)
    end

    entry = find_matching_alias(normalized_description, raw_description)
    return unmatched_result(raw_description, normalized_description) unless entry

    payload = {
      "status" => "matched",
      "needs_review" => false,
      "alias_id" => entry.id,
      "match_type" => entry.match_type,
      "raw_description" => raw_description,
      "normalized_description" => normalized_description,
      "legal_name" => entry.legal_name,
      "commercial_name" => entry.commercial_name.presence || entry.merchant_name,
      "tax_id" => entry.tax_id,
      "confidence" => 1.0,
      "pipeline_stage" => "deterministic_alias"
    }.compact

    if entry.catalog_item.present? && amount.present?
      inferred = infer_from_catalog(entry.catalog_item, amount: amount, currency: currency)
      payload.merge!(inferred) if inferred.present?
    end

    Result.new(
      matched: true,
      merchant_id: entry.merchant_id,
      category_id: entry.default_category_id,
      alias_id: entry.id,
      normalization_payload: payload
    )
  end

  def apply_to_transaction(transaction, description:, amount: nil, currency: nil, persist: false)
    result = resolve(description: description, amount: amount, currency: currency)

    updated_extra = (transaction.extra.is_a?(Hash) ? transaction.extra.deep_dup : {})
    updated_extra["normalization"] = result.normalization_payload
    transaction.extra = updated_extra

    if result.matched?
      if can_assign_merchant?(transaction)
        transaction.merchant_id = result.merchant_id
      end

      if result.category_id.present? && can_assign_category?(transaction)
        transaction.category_id = result.category_id
      end
    end

    transaction.save! if persist && transaction.changed?
    result
  end

  # Re-evaluates transactions currently sitting in the manual review queue
  # for this family (e.g. right after creating a new MerchantAlias).
  def backfill_unmatched!(limit: 500)
    return 0 unless @family_id.present?

    updated_count = 0
    Transaction
      .where(family_id: @family_id)
      .unmatched_normalization
      .includes(:entry, :merchant)
      .limit(limit)
      .find_each do |transaction|
        entry = transaction.entry
        raw_desc = transaction.normalization_metadata["raw_description"].presence || entry&.name
        next if raw_desc.blank?

        result = apply_to_transaction(
          transaction,
          description: raw_desc,
          amount: entry&.amount,
          currency: entry&.currency,
          persist: true
        )
        updated_count += 1 if result.matched?
      end

    updated_count
  end

  private

    def find_matching_alias(normalized_description, raw_description)
      candidates = cached_aliases_for(@family_id)
      candidates.find do |entry|
        matches_entry?(entry, normalized_description, raw_description)
      end
    end

    def cached_aliases_for(family_id)
      family_entries = if family_id.present?
        Rails.cache.fetch(self.class.cache_key(family_id), expires_in: CACHE_TTL) do
          load_alias_entries(family_id: family_id)
        end
      else
        []
      end

      global_entries = Rails.cache.fetch(self.class.cache_key(nil), expires_in: CACHE_TTL) do
        load_alias_entries(family_id: nil)
      end

      family_entries + global_entries
    end

    def load_alias_entries(family_id:)
      records = MerchantAlias
        .active
        .where(family_id: family_id)
        .includes(:merchant, :default_catalog_item)
        .to_a

      records.sort_by! do |record|
        [
          record.priority,
          MATCH_TYPE_RANK.fetch(record.match_type, 99),
          -record.normalized_pattern.length
        ]
      end

      records.map do |record|
        merchant = record.merchant
        catalog = record.default_catalog_item

        AliasEntry.new(
          id: record.id,
          family_id: record.family_id,
          merchant_id: record.merchant_id,
          default_category_id: record.default_category_id,
          pattern: record.pattern,
          normalized_pattern: record.normalized_pattern,
          match_type: record.match_type,
          priority: record.priority,
          merchant_name: merchant&.name,
          legal_name: merchant&.legal_name,
          commercial_name: merchant&.commercial_name,
          tax_id: merchant&.tax_id,
          catalog_item: catalog&.active? ? {
            id: catalog.id,
            commercial_item_name: catalog.commercial_item_name,
            unit_of_measure: catalog.unit_of_measure,
            reference_unit_price: catalog.reference_unit_price&.to_d&.to_s("F"),
            currency: catalog.currency
          } : nil
        )
      end
    end

    def matches_entry?(entry, normalized_description, raw_description)
      case entry.match_type
      when "exact"
        normalized_description == entry.normalized_pattern
      when "prefix"
        normalized_description.start_with?(entry.normalized_pattern)
      when "contains"
        normalized_description.include?(entry.normalized_pattern)
      when "regex"
        regex = build_safe_regex(entry.pattern)
        return false unless regex

        regex.match?(raw_description) || regex.match?(normalized_description)
      else
        false
      end
    rescue Regexp::TimeoutError
      Rails.logger.warn("TransactionNormalizer regex timed out for alias=#{entry.id}")
      false
    end

    def build_safe_regex(pattern)
      Regexp.new(pattern.to_s, Regexp::IGNORECASE, timeout: MerchantAlias::REGEX_TIMEOUT_SECONDS)
    rescue ArgumentError
      Regexp.new(pattern.to_s, Regexp::IGNORECASE)
    rescue RegexpError
      nil
    end

    def infer_from_catalog(catalog_hash, amount:, currency:)
      price_str = catalog_hash[:reference_unit_price]
      return nil if price_str.blank?

      item_currency = catalog_hash[:currency]
      if currency.present? && item_currency.present? && currency.to_s.upcase != item_currency.to_s.upcase
        return nil
      end

      unit_price = BigDecimal(price_str)
      abs_amount = BigDecimal(amount.to_s).abs
      return nil if unit_price <= 0 || abs_amount <= 0

      quantity = (abs_amount / unit_price).round(4)

      {
        "catalog_item_id" => catalog_hash[:id],
        "item_name" => catalog_hash[:commercial_item_name],
        "unit_price" => unit_price.to_s("F"),
        "inferred_quantity" => quantity.to_s("F"),
        "unit_of_measure" => catalog_hash[:unit_of_measure],
        "estimated" => true
      }
    rescue ArgumentError, TypeError
      nil
    end

    def can_assign_merchant?(transaction)
      return false if transaction.respond_to?(:locked?) && transaction.locked?(:merchant_id)
      return false if transaction.merchant.is_a?(FamilyMerchant)

      true
    end

    def can_assign_category?(transaction)
      return false if transaction.respond_to?(:locked?) && transaction.locked?(:category_id)
      return false if transaction.category_id.present?

      true
    end

    def unmatched_result(raw_description, normalized_description)
      Result.new(
        matched: false,
        merchant_id: nil,
        category_id: nil,
        alias_id: nil,
        normalization_payload: {
          "status" => "unmatched",
          "needs_review" => true,
          "raw_description" => raw_description,
          "normalized_description" => normalized_description,
          "pipeline_stage" => "manual_review_queue"
        }
      )
    end
end
