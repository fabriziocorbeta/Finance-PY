# frozen_string_literal: true

class CreditCard::InstallmentProjector
  DEFAULT_MONTHS = 12
  MAX_MONTHS = 24

  def self.for_card(credit_card, months: DEFAULT_MONTHS, start_date: Date.current)
    target_currency = credit_card&.account&.currency || credit_card&.family&.currency || "PYG"
    new(months: months, start_date: start_date, target_currency: target_currency).project_cards([ credit_card ])
  end

  def self.for_family(family, user: nil, months: DEFAULT_MONTHS, start_date: Date.current, financial_scope: Current.active_financial_scope)
    accounts = family.accounts.visible.for_financial_scope(financial_scope).where(accountable_type: "CreditCard").includes(:accountable)
    accounts = accounts.accessible_by(user) if user.present?
    cards = accounts.filter_map(&:credit_card)
    new(months: months, start_date: start_date, target_currency: family.currency).project_cards(cards)
  end

  def initialize(months: DEFAULT_MONTHS, start_date: Date.current, target_currency: "PYG")
    parsed = months.to_i
    @months = parsed.positive? ? [ parsed, MAX_MONTHS ].min : DEFAULT_MONTHS
    @reference_month = start_date.to_date.beginning_of_month
    @target_currency = target_currency.presence || "PYG"
  end

  def project_cards(credit_cards)
    buckets = build_empty_buckets
    totals_by_currency = Hash.new(0.to_d)
    active_plans_count = 0

    Array(credit_cards).each do |card|
      next unless card

      account = card.account
      card.active_installment_plans.each do |plan|
        active_plans_count += 1
        schedule_plan_into_buckets(plan, card: card, account: account, buckets: buckets, totals_by_currency: totals_by_currency)
      end
    end

    months_list = buckets.values.map do |bucket|
      formatted = {}
      total_in_target = 0.to_d
      bucket[:totals_by_currency].each do |currency, amount|
        formatted[currency] = format_amount(amount, currency)
        total_in_target += convert_to_target(amount, currency)
      end

      bucket.merge(
        formatted_totals: formatted,
        total: total_in_target,
        count: bucket[:items].size
      )
    end

    {
      horizon_months: @months,
      active_plans_count: active_plans_count,
      months: months_list,
      totals_by_currency: totals_by_currency,
      formatted_totals: format_currency_hash(totals_by_currency),
      monthly_commitment_by_currency: months_list.first&.dig(:totals_by_currency) || {},
      formatted_monthly_commitment: months_list.first&.dig(:formatted_totals) || {}
    }
  end

  private

    def build_empty_buckets
      (0...@months).each_with_object({}) do |offset, hash|
        month_date = @reference_month + offset.months
        key = month_date.strftime("%Y-%m")
        hash[key] = {
          month: key,
          date: month_date,
          label: I18n.l(month_date, format: "%b %Y"),
          totals_by_currency: Hash.new(0.to_d),
          items: []
        }
      end
    end

    def schedule_plan_into_buckets(plan, card:, account:, buckets:, totals_by_currency:)
      total_count = plan["installments_count"].to_i
      paid_count = plan["paid_installments"].to_i
      remaining = total_count - paid_count
      return unless remaining.positive?

      installment_amount = BigDecimal(plan["installment_amount"].to_s)
      return unless installment_amount.positive?

      currency = (plan["currency"].presence || account&.currency || "PYG").to_s.upcase
      plan_start_month = parse_date(plan["start_date"]).beginning_of_month
      first_unpaid_month = [ @reference_month, plan_start_month + paid_count.months ].max

      remaining.times do |idx|
        target_month = first_unpaid_month + idx.months
        key = target_month.strftime("%Y-%m")
        bucket = buckets[key]
        next unless bucket

        bucket[:totals_by_currency][currency] += installment_amount
        totals_by_currency[currency] += installment_amount

        bucket[:items] << {
          account_id: account&.id,
          account_name: account&.name,
          credit_card_id: card.id,
          plan_id: plan["id"],
          merchant: plan["merchant"],
          description: plan["description"],
          installment_number: paid_count + idx + 1,
          installments_count: total_count,
          amount: installment_amount,
          formatted_amount: format_amount(installment_amount, currency),
          currency: currency
        }
      end
    end

    def parse_date(value)
      return @reference_month if value.blank?

      Date.parse(value.to_s)
    rescue ArgumentError, TypeError
      @reference_month
    end

    def format_currency_hash(hash)
      hash.transform_keys(&:to_s).each_with_object({}) do |(currency, amount), out|
        out[currency] = format_amount(amount, currency)
      end
    end

    def format_amount(amount, currency)
      Money.new(amount, currency).format
    rescue Money::Currency::UnknownCurrencyError
      "#{currency} #{amount.to_f}"
    end

    def convert_to_target(amount, from_currency)
      return amount if from_currency.blank? || from_currency == @target_currency

      Money.new(amount, from_currency).exchange_to(@target_currency).amount
    rescue Money::ConversionError, Money::Currency::UnknownCurrencyError
      amount
    end
end
