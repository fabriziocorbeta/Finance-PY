# frozen_string_literal: true

module InboundPurchase
  class Processor
    class Error < StandardError; end

    Result = Struct.new(
      :status,
      :entry,
      :transaction,
      :account,
      :category,
      :installment_plan,
      :categorization_level,
      :parsed_amount,
      :purchase_currency,
      :fx_applied,
      keyword_init: true
    ) do
      def duplicate?
        status == :duplicate
      end

      def created?
        status == :created
      end
    end

    FUEL_MERCHANT_KEYWORDS = %w[PETROBRAS COPETROL PUMA ENERGY BARCOS PETROPAR SHELL ENEX].freeze

    LOCAL_PY_KEYWORD_GROUPS = [
      {
        keywords: %w[superseis stock biggie casa\ rica salemma arete real luisito fortis el\ pueblo gran\ via supermercado despensa minimarket],
        category_names: %w[supermercado supermercados despensa alimentos comida compras groceries supermarket]
      },
      {
        keywords: %w[petrobras copetrol puma energy barcos petropar shell enex estacion\ de\ servicio combustible],
        category_names: %w[combustible gasolina nafta transporte auto fuel gas]
      },
      {
        keywords: %w[punto\ farma farmaoliva farmacenter catedral scappini farmacia sanatorio clinica hospital migone bautista la\ costa],
        category_names: %w[salud farmacia medicina bienestar health medical pharmacy]
      },
      {
        keywords: %w[pedidosya monchis rappi mcdonald burger\ king kfc mostaza pizza\ hut domino juan\ valdez havanna cafe restaurante lomiteria bar cerveceria bellini churrasqueria la\ vienesa],
        category_names: %w[restaurantes comida cafe delivery salidas dining food restaurant]
      },
      {
        keywords: %w[uber bolt muv peaje estacionamiento parking taxi],
        category_names: %w[transporte movilidad uber taxi transport]
      },
      {
        keywords: %w[tigo personal claro vox ande essap copaco internet fibra],
        category_names: %w[servicios telefonia internet luz agua utilities]
      },
      {
        keywords: %w[netflix spotify apple.com apple\ bill google youtube disney hbo amazon\ prime cinemark villamorra cines],
        category_names: %w[entretenimiento suscripciones streaming ocio entertainment]
      },
      {
        keywords: %w[nissei paseo\ la\ galeria del\ sol mariscal zara ferrex gonzalez\ gimenez tupi bristol shopping],
        category_names: %w[compras shopping ropa hogar tecnologia retail]
      }
    ].freeze

    CURRENCY_PATTERNS = [
      [ /\bBRL\b|R\$/i, "BRL" ],
      [ /\bPYG\b|Gs\.?|₲/i, "PYG" ],
      [ /\bUSD\b|US\$|U\$S|\$/i, "USD" ],
      [ /\bEUR\b|€/i, "EUR" ],
      [ /\bARS\b/i, "ARS" ]
    ].freeze

    def initialize(params, family:, user: nil, source: "apple_pay")
      @params = (params || {}).to_h.with_indifferent_access
      @family = family
      @user = user
      @source = source.presence || "apple_pay"

      @account_id = @params[:account_id].to_s.presence
      @wallet_card_name = (@params[:wallet_card_name].presence || @params[:card_name].presence)&.to_s&.strip
      @card_identifier = (@params[:card_identifier].presence || @params[:card_last_four].presence)&.to_s&.strip
      @institution_name = @params[:institution_name].to_s.strip.presence
      @default_account_id = @params[:default_account_id].to_s.strip.presence

      @raw_amount = @params[:amount]
      @explicit_currency = @params[:currency].to_s.strip.upcase.presence
      @merchant = @params[:merchant].to_s.strip
      @item = @params[:item].to_s.strip
      @category_id = @params[:category_id].to_s.strip.presence
      @category_name = @params[:category_name].to_s.strip.presence
      @notes = @params[:notes].to_s.strip.presence
      @timestamp = (@params[:timestamp].presence || @params[:date].presence).to_s
      @raw_text = @params[:raw_text].to_s
      @nature = @params[:nature].to_s.downcase
      @latitude = @params[:latitude]
      @longitude = @params[:longitude]
      @device = @params[:device].to_s.strip.presence
      @installments_count = (@params[:installments].presence || @params[:installments_count].presence).to_i
      @ai_categorize = ActiveModel::Type::Boolean.new.cast(@params[:ai_categorize]) || false
      @explicit_external_id = @params[:external_id].to_s.strip.presence
    end

    def process
      account = resolve_target_account
      parsed = parse_amount_and_currency!
      raw_abs_amount = parsed[:amount]
      purchase_currency = @explicit_currency || parsed[:currency] || account.currency

      signed_purchase_amount = @nature == "income" ? -raw_abs_amount : raw_abs_amount
      conversion = convert_for_account(signed_purchase_amount, purchase_currency: purchase_currency, account: account)

      transaction = build_transaction(account: account, entry_amount: conversion[:amount], entry_currency: conversion[:currency], fx_metadata: conversion[:fx_metadata])
      categorization_level = categorize_transaction!(transaction, account: account, entry_amount: conversion[:amount], entry_currency: conversion[:currency], raw_abs_amount: raw_abs_amount, purchase_currency: purchase_currency)

      transaction.extra[@source]["categorization_level"] = categorization_level if transaction.extra[@source].is_a?(Hash)

      entry = Entry.new(
        account: account,
        date: parsed_date,
        name: description,
        notes: @notes,
        amount: conversion[:amount],
        currency: conversion[:currency],
        source: @source,
        external_id: resolved_external_id,
        entryable: transaction
      )

      installment_plan = nil

      account.with_lock do
        existing = find_duplicate_entry(account, entry_amount: conversion[:amount])
        if existing
          return Result.new(
            status: :duplicate,
            entry: existing,
            transaction: existing.entryable,
            account: account,
            category: existing.entryable.try(:category),
            categorization_level: categorization_level,
            parsed_amount: raw_abs_amount,
            purchase_currency: purchase_currency,
            fx_applied: conversion[:fx_metadata].present?
          )
        end

        Entry.transaction(requires_new: true) do
          entry.save!

          if create_installment_plan?(account)
            installment_plan = account.credit_card.add_installment_plan!(
              merchant: description,
              description: @item.presence,
              total_amount: conversion[:amount].abs,
              currency: conversion[:currency],
              installments_count: @installments_count,
              paid_installments: 0,
              start_date: parsed_date
            )
            transaction.extra[@source]["installment_plan_id"] = installment_plan["id"]
            transaction.update_column(:extra, transaction.extra)
          end
        end
      end

      matched_transfer = auto_match_family_transfers(account.family, entry)
      sync_affected_accounts(entry, matched_transfer)
      apply_family_rules(account.family)

      Result.new(
        status: :created,
        entry: entry,
        transaction: transaction,
        account: account,
        category: transaction.category,
        installment_plan: installment_plan,
        categorization_level: categorization_level,
        parsed_amount: raw_abs_amount,
        purchase_currency: purchase_currency,
        fx_applied: conversion[:fx_metadata].present?
      )
    rescue ActiveRecord::RecordInvalid => e
      if defined?(entry) && entry&.errors&.of_kind?(:external_id, :taken)
        existing = account.entries.find_by(source: @source, external_id: resolved_external_id)
        return Result.new(
          status: :duplicate,
          entry: existing,
          transaction: existing&.entryable,
          account: account,
          category: existing&.entryable.try(:category),
          parsed_amount: raw_abs_amount,
          purchase_currency: purchase_currency
        )
      end
      raise Error, e.message
    rescue ActiveRecord::RecordNotUnique
      existing = account.entries.find_by(source: @source, external_id: resolved_external_id)
      Result.new(
        status: :duplicate,
        entry: existing,
        transaction: existing&.entryable,
        account: account,
        category: existing&.entryable.try(:category),
        parsed_amount: raw_abs_amount,
        purchase_currency: purchase_currency
      )
    end

    def preview
      account = resolve_target_account
      parsed = parse_amount_and_currency!
      raw_abs_amount = parsed[:amount]
      purchase_currency = @explicit_currency || parsed[:currency] || account.currency
      signed_purchase_amount = @nature == "income" ? -raw_abs_amount : raw_abs_amount
      conversion = convert_for_account(signed_purchase_amount, purchase_currency: purchase_currency, account: account)

      transaction = build_transaction(account: account, entry_amount: conversion[:amount], entry_currency: conversion[:currency], fx_metadata: conversion[:fx_metadata])
      categorization_level = categorize_transaction!(transaction, account: account, entry_amount: conversion[:amount], entry_currency: conversion[:currency], raw_abs_amount: raw_abs_amount, purchase_currency: purchase_currency)

      {
        account_id: account.id,
        account_name: account.name,
        account_currency: account.currency,
        parsed_amount: raw_abs_amount.to_f,
        purchase_currency: purchase_currency,
        entry_amount: conversion[:amount].to_f,
        entry_currency: conversion[:currency],
        fx_applied: conversion[:fx_metadata].present?,
        description: description,
        date: parsed_date.iso8601,
        category_id: transaction.category_id,
        category_name: transaction.category&.name,
        categorization_level: categorization_level,
        installments_count: create_installment_plan?(account) ? @installments_count : nil
      }
    end

    private

      def resolve_target_account
        CardAccountResolver.new(family: @family, user: @user).resolve(
          account_id: @account_id,
          wallet_card_name: @wallet_card_name,
          card_identifier: @card_identifier,
          institution_name: @institution_name,
          default_account_id: @default_account_id
        )
      rescue CardAccountResolver::Error => e
        raise Error, e.message
      end

      def parse_amount_and_currency!
        raise Error, "amount is required" if @raw_amount.blank?

        if @raw_amount.is_a?(Numeric)
          val = BigDecimal(@raw_amount.to_s).abs
          raise Error, "amount must be greater than 0" unless val.positive?

          return { amount: val, currency: nil }
        end

        raw_str = @raw_amount.to_s.strip
        detected_currency = detect_currency(raw_str)
        normalized = normalize_amount_string(raw_str)
        raise Error, "amount is required and must be numeric" if normalized.blank?

        val = BigDecimal(normalized).abs
        raise Error, "amount must be greater than 0" unless val.positive?

        { amount: val, currency: detected_currency }
      rescue ArgumentError, TypeError
        raise Error, "amount is required and must be numeric"
      end

      def detect_currency(raw_str)
        CURRENCY_PATTERNS.each do |pattern, iso|
          return iso if raw_str.match?(pattern)
        end
        nil
      end

      def normalize_amount_string(raw_str)
        str = raw_str.gsub(/[^\d.,\-]/, "").sub(/\A-+/, "")
        return str if str.empty?

        has_dot = str.include?(".")
        has_comma = str.include?(",")

        if has_dot && has_comma
          if str.rindex(",") > str.rindex(".")
            str.delete(".").sub(",", ".")
          else
            str.delete(",")
          end
        elsif has_dot
          if str.count(".") > 1
            str.delete(".")
          else
            groups = str.split(".")
            groups.size > 1 && groups.last.length == 3 ? str.delete(".") : str
          end
        elsif has_comma
          if str.count(",") > 1
            str.delete(",")
          else
            groups = str.split(",")
            if groups.size > 1 && groups.last.length == 3
              str.delete(",")
            elsif groups.size > 1 && groups.last.length <= 2
              str.sub(",", ".")
            else
              str
            end
          end
        else
          str
        end
      end

      def convert_for_account(signed_amount, purchase_currency:, account:)
        target_currency = account.currency.to_s.upcase
        source_currency = purchase_currency.to_s.upcase

        if source_currency == target_currency
          return { amount: signed_amount, currency: target_currency, fx_metadata: nil }
        end

        rate = lookup_exchange_rate(from: source_currency, to: target_currency, date: parsed_date)
        if rate && rate.positive?
          precision = target_currency == "PYG" ? 0 : 2
          converted = (signed_amount * rate).round(precision)
          {
            amount: converted,
            currency: target_currency,
            fx_metadata: {
              "original_amount" => signed_amount.abs.to_s("F"),
              "original_currency" => source_currency,
              "exchange_rate" => rate.to_s("F")
            }
          }
        else
          Rails.logger.warn("InboundPurchase::Processor missing FX rate #{source_currency}->#{target_currency} on #{parsed_date}; saving in #{source_currency}")
          { amount: signed_amount, currency: source_currency, fx_metadata: nil }
        end
      end

      def lookup_exchange_rate(from:, to:, date:)
        direct = ExchangeRate.find_or_fetch_rate(from: from, to: to, date: date)&.rate
        return direct.to_d if direct&.to_d&.positive?

        inverse = ExchangeRate.find_or_fetch_rate(from: to, to: from, date: date)&.rate
        return (1.to_d / inverse.to_d) if inverse&.to_d&.positive?

        nil
      rescue => e
        Rails.logger.warn("InboundPurchase::Processor FX lookup failed (#{from}->#{to}): #{e.message}")
        nil
      end

      def build_transaction(account:, entry_amount:, entry_currency:, fx_metadata:)
        source_payload = {
          "source" => @source,
          "raw_text" => @raw_text.presence,
          "merchant_raw" => @merchant.presence,
          "item" => @item.presence,
          "wallet_card_name" => @wallet_card_name,
          "card_identifier" => @card_identifier,
          "installments_count" => (create_installment_plan?(account) ? @installments_count : nil),
          "fx" => fx_metadata
        }.compact

        extra = {
          @source => source_payload,
          "source" => @source,
          "raw_text" => @raw_text.presence
        }.merge(location_extra).compact

        tx = Transaction.new(family: account.family, extra: extra)
        if fx_metadata.present?
          tx.exchange_rate = fx_metadata["exchange_rate"]
        end
        tx
      end

      def categorize_transaction!(transaction, account:, entry_amount:, entry_currency:, raw_abs_amount:, purchase_currency:)
        family = account.family

        # Level 1: Explicit category_id or category_name
        if @category_id.present?
          if (cat = family.categories.find_by(id: @category_id))
            transaction.category = cat
            return "L1_explicit"
          end
        elsif @category_name.present?
          if (cat = family.categories.where("LOWER(TRIM(name)) = ?", @category_name.downcase).first)
            transaction.category = cat
            return "L1_explicit"
          end
        end

        # Level 2: Deterministic alias normalization (TransactionNormalizer)
        TransactionNormalizer.new(family: family).apply_to_transaction(
          transaction,
          description: description,
          amount: entry_amount,
          currency: entry_currency,
          persist: false
        )
        return "L2_normalizer" if transaction.category_id.present?

        # Level 3: Previous categorized family history for similar normalized merchant name
        if (history_match = find_family_history_match(family))
          transaction.category_id = history_match.category_id
          transaction.merchant_id ||= history_match.merchant_id
          return "L3_history"
        end

        # Level 4: Local Paraguay keywords (plus fleet fuel category if applicable)
        if (keyword_cat = find_local_keyword_category(family))
          transaction.category = keyword_cat
          return "L4_keywords"
        end

        # Level 5: Opt-in AI fallback via OpenAI::Client
        if @ai_categorize && Setting.openai_access_token.present?
          if (ai_cat = infer_category_with_ai(family, amount: raw_abs_amount, currency: purchase_currency))
            transaction.category = ai_cat
            return "L5_ai"
          end
        end

        nil
      end

      def find_family_history_match(family)
        normalized = TransactionNormalizer.normalize_text(@merchant.presence || description)
        stem = normalized.gsub(/\b\d+\b/, " ").gsub(/\s+/, " ").strip
        return nil if stem.length < 3

        tokens = stem.split(" ").first(2).join(" ")
        pattern = "%#{ActiveRecord::Base.sanitize_sql_like(tokens)}%"

        Transaction.joins(:entry)
          .left_joins(:merchant)
          .where(family_id: family.id)
          .where.not(category_id: nil)
          .where("entries.name ILIKE :q OR merchants.name ILIKE :q", q: pattern)
          .order("entries.date DESC, transactions.created_at DESC")
          .first
      end

      def find_local_keyword_category(family)
        haystack = TransactionNormalizer.normalize_text("#{@merchant} #{@item}")
        return nil if haystack.blank?

        if fuel_merchant? && family.fleet_vehicles.exists?
          return family.categories.find_or_create_by!(name: "Combustible") do |category|
            category.color = "#f59e0b"
            category.lucide_icon = "fuel"
          end
        end

        family_categories = family.categories.to_a
        return nil if family_categories.empty?

        LOCAL_PY_KEYWORD_GROUPS.each do |group|
          next unless group[:keywords].any? { |kw| haystack.include?(kw) }

          matched = find_matching_category(family_categories, group[:category_names])
          return matched if matched
        end

        nil
      end

      def fuel_merchant?
        upcase = "#{@merchant} #{@item}".upcase
        FUEL_MERCHANT_KEYWORDS.any? { |kw| upcase.include?(kw) }
      end

      def find_matching_category(categories, candidate_names)
        normalized_candidates = candidate_names.map { |n| TransactionNormalizer.normalize_text(n) }

        # Exact match first
        exact = categories.find do |cat|
          normalized_candidates.include?(TransactionNormalizer.normalize_text(cat.name))
        end
        return exact if exact

        # Partial match fallback
        categories.find do |cat|
          cat_norm = TransactionNormalizer.normalize_text(cat.name)
          normalized_candidates.any? { |cand| cat_norm.include?(cand) || cand.include?(cat_norm) }
        end
      end

      def infer_category_with_ai(family, amount:, currency:)
        categories = family.categories.alphabetically.to_a
        return nil if categories.empty?

        client_options = {
          access_token: Setting.openai_access_token,
          request_timeout: 8
        }
        client_options[:uri_base] = Setting.openai_uri_base if Setting.openai_uri_base.present?

        client = ::OpenAI::Client.new(**client_options)
        model = Setting.openai_model.presence || Provider::Openai::DEFAULT_MODEL
        category_names = categories.map(&:name)

        response = client.chat(
          parameters: {
            model: model,
            temperature: 0,
            max_tokens: 40,
            messages: [
              {
                role: "system",
                content: "Pick the single best matching category name from the provided list for a personal finance expense in Paraguay. Reply ONLY with the exact category name from the list, or NONE."
              },
              {
                role: "user",
                content: "Merchant: #{description}\nAmount: #{amount} #{currency}\nCategories: #{category_names.join(', ')}"
              }
            ]
          }
        )

        suggested = response.dig("choices", 0, "message", "content").to_s.strip
        return nil if suggested.blank? || suggested.casecmp?("NONE")

        categories.find { |cat| cat.name.casecmp?(suggested) } ||
          categories.find { |cat| suggested.downcase.include?(cat.name.downcase) }
      rescue => e
        Rails.logger.warn("InboundPurchase::Processor L5 AI categorization skipped: #{e.class} - #{e.message}")
        nil
      end

      def create_installment_plan?(account)
        @installments_count > 1 && account.credit_card? && @nature != "income"
      end

      def find_duplicate_entry(account, entry_amount:)
        if @explicit_external_id.present?
          by_ext = account.entries.find_by(source: @source, external_id: @explicit_external_id)
          return by_ext if by_ext
        end

        account.entries.find_by(
          source: @source,
          date: (parsed_date - 1.day)..(parsed_date + 1.day),
          amount: entry_amount,
          name: description
        )
      end

      def resolved_external_id
        @explicit_external_id || Digest::SHA256.hexdigest("#{@source}|#{@raw_amount}|#{@timestamp}|#{@merchant}|#{@wallet_card_name}")
      end

      def parsed_date
        return Date.current if @timestamp.blank?

        Time.zone.parse(@timestamp)&.to_date || Date.current
      rescue ArgumentError, TypeError
        Date.current
      end

      def description
        [ @merchant, @item ].reject(&:blank?).join(" - ").presence || "Apple Pay"
      end

      def location_extra
        extra = {}
        lat = parsed_coordinate(@latitude)
        lng = parsed_coordinate(@longitude)
        if lat && lng
          extra["latitude"] = lat
          extra["longitude"] = lng
        end
        extra["device"] = @device if @device.present?
        extra
      end

      def parsed_coordinate(value)
        return nil if value.blank?

        parsed = Float(value)
        parsed.finite? ? parsed : nil
      rescue ArgumentError, TypeError
        nil
      end

      def auto_match_family_transfers(family, entry)
        return nil if family.nil?

        family.auto_match_transfers!
        tx = entry.transaction.reload
        tx.transfer_as_inflow || tx.transfer_as_outflow
      rescue => e
        Rails.logger.error("InboundPurchase::Processor auto transfer match error: #{e.message}")
        nil
      end

      def sync_affected_accounts(entry, matched_transfer)
        if matched_transfer.present?
          matched_transfer.sync_account_later
        else
          entry.sync_account_later
        end
      rescue => e
        Rails.logger.error("InboundPurchase::Processor account sync error: #{e.message}")
      end

      def apply_family_rules(family)
        family.rules.where(active: true, resource_type: "transaction").find_each do |rule|
          RuleJob.perform_later(rule)
        end
      rescue => e
        Rails.logger.error("InboundPurchase::Processor rule application error: #{e.message}")
      end
  end
end
