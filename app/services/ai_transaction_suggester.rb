# frozen_string_literal: true

class AiTransactionSuggester
  FUEL_LINE_KEYWORDS = MerchantNormalization::InvoiceLearner::FUEL_ITEM_KEYWORDS

  def initialize(family:, user:)
    @family = family
    @user = user
  end

  def suggest_from_invoice(invoice_data)
    data = (invoice_data || {}).with_indifferent_access
    currency = (data[:currency].presence || family.currency).to_s.upcase
    direction = data[:direction].to_s == "income" ? "income" : "expense"
    merchant_label = data[:commercial_name].presence || data[:merchant].presence || data[:legal_name].presence || "Factura"
    amount = data[:amount]&.to_f
    date = data[:date].presence || Date.current.strftime("%Y-%m-%d")

    merchant_record = find_or_upsert_merchant(
      tax_id: data[:tax_id],
      names: [ data[:commercial_name], data[:merchant], data[:legal_name] ],
      legal_name: data[:legal_name],
      commercial_name: data[:commercial_name]
    )

    normalized_items = normalize_line_items(data[:line_items], currency)
    upsert_catalog_items(merchant_record, normalized_items, currency: currency, date: date) if merchant_record

    fuel_suggestion = build_fuel_suggestion(data[:line_items])
    category_record = resolve_category(
      explicit_name: nil,
      merchant_label: merchant_label,
      summary_text: [ data[:summary], normalized_items.map { |li| li[:description] }.join(" ") ].compact.join(" "),
      merchant_record: merchant_record,
      amount: amount,
      currency: currency,
      is_fuel: fuel_suggestion.present?
    )

    account_record = suggest_account(
      payment_method: data[:payment_method],
      currency: currency
    )

    {
      name: merchant_record&.display_commercial_name.presence || merchant_record&.name.presence || merchant_label,
      amount: amount,
      amount_cents: to_amount_cents(amount, currency),
      currency: currency,
      date: date,
      nature: direction,
      notes: build_invoice_notes(data),
      payment_method: data[:payment_method].presence,
      suggested_account: serialize_account(account_record),
      suggested_category: serialize_category(category_record),
      suggested_merchant: serialize_merchant(merchant_record),
      suggested_fuel_log: fuel_suggestion,
      line_items: normalized_items
    }
  end

  def suggest_from_text_items(raw_items)
    Array(raw_items).map do |raw|
      item = raw.with_indifferent_access
      currency = (item[:currency].presence || family.currency).to_s.upcase
      direction = item[:direction].to_s == "income" ? "income" : "expense"
      name = item[:name].presence || item[:merchant].presence || "Movimiento"
      merchant_label = item[:merchant].presence || name
      amount = item[:amount]&.to_f
      date = item[:date].presence || Date.current.strftime("%Y-%m-%d")

      merchant_record = find_merchant(tax_id: nil, names: [ merchant_label, name ])
      category_record = resolve_category(
        explicit_name: item[:category_name],
        merchant_label: merchant_label,
        summary_text: "#{name} #{item[:notes]}",
        merchant_record: merchant_record,
        amount: amount,
        currency: currency,
        is_fuel: false
      )
      account_record = suggest_account(
        payment_method: item[:payment_method],
        currency: currency
      )

      {
        name: name,
        amount: amount,
        amount_cents: to_amount_cents(amount, currency),
        currency: currency,
        date: date,
        nature: direction,
        notes: item[:notes].presence,
        payment_method: item[:payment_method].presence,
        suggested_account: serialize_account(account_record),
        suggested_category: serialize_category(category_record),
        suggested_merchant: serialize_merchant(merchant_record)
      }
    end
  end

  private

    attr_reader :family, :user

    def writable_transactional_accounts
      @writable_transactional_accounts ||= family.accounts
        .visible
        .writable_by(user)
        .where(accountable_type: %w[Depository CreditCard])
        .to_a
        .reject { |acc| acc.respond_to?(:scheduled_savings?) && acc.scheduled_savings? }
    end

    def suggest_account(payment_method:, currency:)
      candidates = writable_transactional_accounts
      return family.accounts.visible.writable_by(user).first if candidates.empty?

      method = payment_method.to_s.downcase
      if method == "cash"
        cash_acc = candidates.find { |a| a.name.to_s.match?(/efectivo|cash|billetera|caja/i) && a.currency.casecmp?(currency) } ||
                   candidates.find { |a| a.name.to_s.match?(/efectivo|cash|billetera|caja/i) }
        return cash_acc if cash_acc
      elsif method == "card"
        card_acc = candidates.find { |a| a.accountable_type == "CreditCard" && a.id == user&.default_account_id } ||
                   candidates.find { |a| a.accountable_type == "CreditCard" && a.currency.casecmp?(currency) }
        return card_acc if card_acc
      end

      if user&.default_account_id.present?
        default_acc = candidates.find { |a| a.id == user.default_account_id }
        return default_acc if default_acc && default_acc.currency.casecmp?(currency)
      end

      same_currency = candidates.select { |a| a.currency.casecmp?(currency) }
      pool = same_currency.presence || candidates

      recent_account_id = Entry.where(account_id: pool.map(&:id))
        .where(entryable_type: "Transaction")
        .order(date: :desc, created_at: :desc)
        .limit(1)
        .pick(:account_id)

      pool.find { |a| a.id == recent_account_id } ||
        (user&.default_account_id && candidates.find { |a| a.id == user.default_account_id }) ||
        pool.first
    end

    def find_or_upsert_merchant(tax_id:, names:, legal_name: nil, commercial_name: nil)
      clean_tax = tax_id.to_s.strip.presence
      clean_legal = legal_name.to_s.strip.presence
      clean_commercial = commercial_name.to_s.strip.presence
      fallback_name = Array(names).compact.map { |n| n.to_s.strip }.reject(&:blank?).first
      display_name = clean_commercial || fallback_name || clean_legal

      existing = find_merchant(tax_id: clean_tax, names: names)
      if existing
        updates = {}
        updates[:commercial_name] = clean_commercial if existing.respond_to?(:commercial_name) && existing.commercial_name.blank? && clean_commercial.present?
        updates[:legal_name] = clean_legal if existing.respond_to?(:legal_name) && existing.legal_name.blank? && clean_legal.present?
        updates[:tax_id] = clean_tax if existing.respond_to?(:tax_id) && existing.tax_id.blank? && clean_tax.present?
        existing.update(updates) if updates.any? && existing.type == "FamilyMerchant"
        return existing
      end

      return nil if display_name.blank? && clean_tax.blank?

      merchant = family.merchants.build(name: display_name || clean_tax)
      merchant.commercial_name = clean_commercial if merchant.respond_to?(:commercial_name=) && clean_commercial.present?
      merchant.legal_name = clean_legal if merchant.respond_to?(:legal_name=) && clean_legal.present?
      merchant.tax_id = clean_tax if merchant.respond_to?(:tax_id=) && clean_tax.present?
      merchant.save!
      @family_merchants = nil
      merchant
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
      Rails.logger.warn("AiTransactionSuggester merchant upsert skipped: #{e.message}")
      find_merchant(tax_id: clean_tax, names: names)
    end

    def normalize_line_items(raw_items, currency)
      Array(raw_items).filter_map do |raw_line|
        line = raw_line.is_a?(Hash) ? raw_line.with_indifferent_access : nil
        next unless line

        desc = line[:description].to_s.strip
        next if desc.blank?

        qty = line[:quantity].to_f
        qty = 1.0 if qty <= 0
        total = line[:total].present? ? line[:total].to_f : nil
        unit_price = line[:unit_price].present? ? line[:unit_price].to_f : nil
        unit_price = (total / qty).round(currency == "PYG" ? 0 : 2) if (unit_price.nil? || unit_price <= 0) && total&.positive?
        total = (unit_price * qty).round(currency == "PYG" ? 0 : 2) if (total.nil? || total <= 0) && unit_price&.positive?

        {
          description: desc,
          quantity: qty,
          unit_price: unit_price,
          unit_of_measure: line[:unit_of_measure].presence || infer_unit_of_measure(desc),
          total: total,
          currency: currency
        }
      end
    end

    def upsert_catalog_items(merchant, normalized_items, currency:, date:)
      return if normalized_items.empty?

      effective_date = begin
        Date.parse(date.to_s)
      rescue ArgumentError, TypeError
        Date.current
      end

      normalized_items.each do |item|
        unit_price = item[:unit_price].to_d rescue 0.to_d
        next if item[:description].blank? || unit_price <= 0

        ci = family.merchant_catalog_items.find_or_initialize_by(
          merchant: merchant,
          commercial_item_name: item[:description]
        )
        ci.unit_of_measure = item[:unit_of_measure].presence || "unit"
        ci.reference_unit_price = unit_price
        ci.currency = currency
        ci.effective_from = effective_date
        ci.active = true
        ci.save!
      end
    rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
      Rails.logger.warn("AiTransactionSuggester catalog item upsert skipped: #{e.message}")
    end

    def infer_unit_of_measure(description)
      upper = ActiveSupport::Inflector.transliterate(description.to_s).upcase
      FUEL_LINE_KEYWORDS.any? { |kw| upper.include?(kw) } ? "liter" : "unit"
    end

    def find_merchant(tax_id:, names:)
      clean_tax = tax_id.to_s.strip.presence
      if clean_tax
        by_tax = family_merchants.find { |m| m.tax_id.to_s.strip.casecmp?(clean_tax) }
        return by_tax if by_tax
      end

      normalized_targets = Array(names)
        .compact
        .map { |n| TransactionNormalizer.normalize_text(n) }
        .reject(&:blank?)
        .uniq
      return nil if normalized_targets.empty?

      family_merchants.find do |m|
        [ m.name, m.try(:commercial_name), m.try(:legal_name) ].compact.any? do |candidate|
          normalized_targets.include?(TransactionNormalizer.normalize_text(candidate))
        end
      end
    end

    def resolve_category(explicit_name:, merchant_label:, summary_text:, merchant_record:, amount:, currency:, is_fuel:)
      if explicit_name.present?
        matched_explicit = match_category_by_name(explicit_name)
        return matched_explicit if matched_explicit
      end

      norm_result = normalizer.resolve(description: merchant_label.to_s, amount: amount, currency: currency)
      if norm_result.matched? && norm_result.category_id.present?
        by_alias = family_categories.find { |c| c.id == norm_result.category_id }
        return by_alias if by_alias
      end

      if merchant_record
        by_merchant_history = Transaction.where(family_id: family.id, merchant_id: merchant_record.id)
          .where.not(category_id: nil)
          .order(created_at: :desc)
          .limit(1)
          .pick(:category_id)
        if by_merchant_history
          cat = family_categories.find { |c| c.id == by_merchant_history }
          return cat if cat
        end
      end

      if (history_cat = match_category_from_history(merchant_label))
        return history_cat
      end

      haystack = TransactionNormalizer.normalize_text("#{merchant_label} #{summary_text}")
      if is_fuel || fuel_text?(haystack)
        fuel_cat = find_matching_category(%w[combustible gasolina nafta transporte auto fuel gas])
        return fuel_cat if fuel_cat
      end

      InboundPurchase::Processor::LOCAL_PY_KEYWORD_GROUPS.each do |group|
        next unless group[:keywords].any? { |kw| haystack.include?(kw) }

        matched = find_matching_category(group[:category_names])
        return matched if matched
      end

      nil
    end

    def match_category_by_name(name)
      target = TransactionNormalizer.normalize_text(name)
      return nil if target.blank?

      family_categories.find do |c|
        TransactionNormalizer.normalize_text(c.name) == target ||
          TransactionNormalizer.normalize_text(c.name_with_parent) == target
      end || family_categories.find do |c|
        norm = TransactionNormalizer.normalize_text(c.name)
        norm.include?(target) || target.include?(norm)
      end
    end

    def match_category_from_history(label)
      normalized = TransactionNormalizer.normalize_text(label)
      stem = normalized.gsub(/\b\d+\b/, " ").gsub(/\s+/, " ").strip
      return nil if stem.length < 3

      tokens = stem.split(" ").first(2).join(" ")
      pattern = "%#{ActiveRecord::Base.sanitize_sql_like(tokens)}%"

      cat_id = Transaction.joins(:entry)
        .left_joins(:merchant)
        .where(family_id: family.id)
        .where.not(category_id: nil)
        .where("entries.name ILIKE :q OR merchants.name ILIKE :q", q: pattern)
        .order("entries.date DESC, transactions.created_at DESC")
        .limit(1)
        .pick(:category_id)

      cat_id ? family_categories.find { |c| c.id == cat_id } : nil
    end

    def find_matching_category(candidate_names)
      normalized_candidates = candidate_names.map { |n| TransactionNormalizer.normalize_text(n) }
      family_categories.find do |c|
        norm = TransactionNormalizer.normalize_text(c.name)
        normalized_candidates.any? { |cand| norm == cand || norm.include?(cand) }
      end
    end

    def fuel_text?(normalized_haystack)
      return false if normalized_haystack.blank?

      up = normalized_haystack.upcase
      InboundPurchase::Processor::FUEL_MERCHANT_KEYWORDS.any? { |kw| up.include?(kw) } ||
        FUEL_LINE_KEYWORDS.any? { |kw| up.include?(kw) }
    end

    def build_fuel_suggestion(line_items)
      return nil unless family.fleet_vehicles.exists?

      fuel_lines = Array(line_items).filter_map do |raw_line|
        line = raw_line.is_a?(Hash) ? raw_line.with_indifferent_access : nil
        next unless line

        desc = line[:description].to_s.strip
        next if desc.blank?

        upper = ActiveSupport::Inflector.transliterate(desc).upcase
        is_fuel_item = line[:unit_of_measure].to_s.downcase == "liter" ||
                       FUEL_LINE_KEYWORDS.any? { |kw| upper.include?(kw) }
        next unless is_fuel_item

        fuel_type, brand = classify_fuel_line(upper, desc)
        {
          fuel_type: fuel_type,
          brand: brand,
          liters: (line[:quantity].presence || 0).to_f,
          cost: (line[:total].presence || line[:unit_price].presence || 0).to_f
        }
      end

      return nil if fuel_lines.empty?

      vehicle = family.fleet_vehicles.order(:created_at).first
      return nil unless vehicle

      {
        fleet_vehicle_id: vehicle.id,
        vehicle_plate: vehicle.plate,
        lines: fuel_lines
      }
    end

    def classify_fuel_line(upper_desc, original_desc)
      fuel_type = if upper_desc.include?("DIESEL") || upper_desc.include?("GASOIL") || upper_desc.include?("EURO")
        "diesel"
      elsif upper_desc.include?("ALCOHOL")
        "alcohol"
      elsif upper_desc.include?("GLP") || upper_desc.include?("GNC")
        "gnc"
      else
        "nafta"
      end

      brand = if upper_desc.include?("PODIUM")
        "Podium"
      elsif upper_desc.include?("GRID")
        "Grid"
      elsif upper_desc.include?("SUPER")
        "Super 97"
      elsif upper_desc.include?("EURO 6")
        "Euro 6"
      elsif upper_desc.include?("EURO 5")
        "Euro 5"
      else
        original_desc.truncate(40)
      end

      [ fuel_type, brand ]
    end

    def build_invoice_notes(data)
      parts = []
      parts << "Factura #{data[:invoice_number]}" if data[:invoice_number].present?
      parts << "RUC #{data[:tax_id]}" if data[:tax_id].present?
      parts << data[:summary] if parts.empty? && data[:summary].present?
      parts.join(" · ").presence
    end

    def to_amount_cents(amount, currency)
      return 0 if amount.nil?

      Money.new(amount.abs, currency).cents
    rescue StandardError
      (amount.to_f.abs * 100).round
    end

    def serialize_account(account)
      return nil unless account

      {
        id: account.id,
        name: account.name,
        account_type: account.accountable_type,
        currency: account.currency
      }
    end

    def serialize_category(category)
      return nil unless category

      {
        id: category.id,
        name: category.name,
        color: category.color,
        icon: category.lucide_icon
      }
    end

    def serialize_merchant(merchant)
      return nil unless merchant

      {
        id: merchant.id,
        name: merchant.display_commercial_name.presence || merchant.name
      }
    end

    def family_categories
      @family_categories ||= family.categories.includes(:parent).to_a
    end

    def family_merchants
      @family_merchants ||= family.merchants.to_a
    end

    def normalizer
      @normalizer ||= TransactionNormalizer.new(family: family)
    end
end
