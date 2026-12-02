class Family::AutoMerchantDetector
  Error = Class.new(StandardError)

  def initialize(family, transaction_ids: [])
    @family = family
    @transaction_ids = transaction_ids
  end

  def auto_detect
    if scope.none?
      Rails.logger.info("No transactions to auto-detect merchants for family #{family.id}")
      return 0
    end

    deterministic_count, remaining_transactions = normalize_deterministically(scope)
    if remaining_transactions.empty?
      Rails.logger.info("Deterministically normalized #{deterministic_count} transactions for family #{family.id}")
      return deterministic_count
    end

    unless llm_provider
      return deterministic_count if deterministic_count > 0

      raise "No LLM provider for auto-detecting merchants"
    end

    Rails.logger.info("Auto-detecting merchants for #{remaining_transactions.size} transactions for family #{family.id} (#{deterministic_count} already resolved deterministically)")

    result = llm_provider.auto_detect_merchants(
      transactions: transactions_input(remaining_transactions),
      user_merchants: user_merchants_input,
      family: family
    )

    unless result.success?
      Rails.logger.error("Failed to auto-detect merchants for family #{family.id}: #{result.error.message}")
      return deterministic_count
    end

    modified_count = deterministic_count
    remaining_transactions.each do |transaction|
      auto_detection = result.data.find { |c| c.transaction_id == transaction.id }
      next unless auto_detection&.business_name.present? && auto_detection&.business_url.present?

      existing_merchant = transaction.merchant

      if existing_merchant.nil?
        # Case 1: No merchant - create/find AI merchant and assign
        merchant_id = find_matching_user_merchant(auto_detection)
        merchant_id ||= find_or_create_ai_merchant(auto_detection)&.id

        if merchant_id.present?
          was_modified = transaction.enrich_attribute(:merchant_id, merchant_id, source: "ai")
          transaction.lock_attr!(:merchant_id)
          modified_count += 1 if was_modified
        end

      elsif existing_merchant.is_a?(ProviderMerchant) && existing_merchant.source != "ai"
        # Case 2: Has provider merchant (non-AI) - enhance it with AI data
        if enhance_provider_merchant(existing_merchant, auto_detection)
          transaction.lock_attr!(:merchant_id)
          modified_count += 1
        end
      end
      # Case 3: AI merchant or FamilyMerchant - skip (already good or user-set)
    end

    modified_count
  end

  private
    attr_reader :family, :transaction_ids

    # For now, OpenAI only, but this should work with any LLM concept provider
    def llm_provider
      Provider::Registry.get_provider(:openai)
    end

    def default_logo_provider_url
      "https://cdn.brandfetch.io"
    end

    def user_merchants_input
      family.merchants.map do |merchant|
        {
          id: merchant.id,
          name: merchant.name
        }
      end
    end

    def normalize_deterministically(transactions)
      normalizer = TransactionNormalizer.new(family: family)
      matched_count = 0
      remaining = []

      transactions.each do |transaction|
        description = [ transaction.entry.name, transaction.entry.notes ].compact.reject(&:empty?).join(" ")
        result = normalizer.resolve(
          description: description,
          amount: transaction.entry.amount,
          currency: transaction.entry.currency
        )

        if result.matched? && transaction.merchant.nil?
          attrs = {
            merchant_id: result.merchant_id,
            extra: (transaction.extra || {}).merge("normalization" => result.normalization_payload)
          }
          attrs[:category_id] = result.category_id if result.category_id.present? && transaction.category_id.nil?

          was_modified = transaction.enrich_attributes(attrs, source: "deterministic_alias")
          transaction.lock_attr!(:merchant_id)
          matched_count += 1 if was_modified
        else
          remaining << transaction
        end
      end

      [ matched_count, remaining ]
    end

    def transactions_input(transactions = scope)
      transactions.map do |transaction|
        {
          id: transaction.id,
          amount: transaction.entry.amount.abs,
          classification: transaction.entry.classification,
          description: [ transaction.entry.name, transaction.entry.notes ].compact.reject(&:empty?).join(" "),
          merchant: transaction.merchant&.name
        }
      end
    end

    def scope
      family.transactions.where(id: transaction_ids)
                         .enrichable(:merchant_id)
                         .includes(:merchant, :entry)
    end

    def find_matching_user_merchant(auto_detection)
      user_merchants_input.find { |m| m[:name] == auto_detection.business_name }&.dig(:id)
    end

    def find_or_create_ai_merchant(auto_detection)
      # Strategy 1: Find existing merchant by website_url (most reliable for deduplication)
      if auto_detection.business_url.present?
        existing = ProviderMerchant.find_by(website_url: auto_detection.business_url)
        return existing if existing
      end

      # Strategy 2: Find by exact name match
      existing = ProviderMerchant.find_by(source: "ai", name: auto_detection.business_name)
      return existing if existing

      # Strategy 3: Create new merchant
      ProviderMerchant.create!(
        source: "ai",
        name: auto_detection.business_name,
        website_url: auto_detection.business_url,
        logo_url: build_logo_url(auto_detection.business_url)
      )
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique
      # Race condition: another process created the merchant between our find and create
      ProviderMerchant.find_by(source: "ai", name: auto_detection.business_name)
    end

    def build_logo_url(business_url)
      return nil unless Setting.brand_fetch_client_id.present? && business_url.present?
      size = Setting.brand_fetch_logo_size
      "#{default_logo_provider_url}/#{business_url}/icon/fallback/lettermark/w/#{size}/h/#{size}?c=#{Setting.brand_fetch_client_id}"
    end

    def enhance_provider_merchant(merchant, auto_detection)
      updates = {}

      # Add website_url if missing
      if merchant.website_url.blank? && auto_detection.business_url.present?
        updates[:website_url] = auto_detection.business_url

        # Add logo if BrandFetch is configured
        if Setting.brand_fetch_client_id.present?
          size = Setting.brand_fetch_logo_size
          updates[:logo_url] = "#{default_logo_provider_url}/#{auto_detection.business_url}/icon/fallback/lettermark/w/#{size}/h/#{size}?c=#{Setting.brand_fetch_client_id}"
        end
      end

      return false if updates.empty?

      merchant.update!(updates)
      true
    rescue ActiveRecord::RecordInvalid => e
      Rails.logger.error("Failed to enhance merchant #{merchant.id}: #{e.message}")
      false
    end
end
