# frozen_string_literal: true

class CreditCard::PayoffSimulator
  MAX_MONTHS = 360
  TRAPPED_CAP_MONTHS = 120
  DEFAULT_MIN_RATE = BigDecimal("0.05")

  def self.for_card(credit_card, **options)
    new(credit_card, **options).simulate
  end

  def self.for_family(family, user: nil, financial_scope: Current.active_financial_scope)
    accounts = family.accounts.visible.for_financial_scope(financial_scope).where(accountable_type: "CreditCard").includes(:accountable)
    accounts = accounts.accessible_by(user) if user.present?

    simulations = accounts.filter_map do |account|
      next unless account.credit_card

      [ account.id, new(account.credit_card).simulate ]
    end.to_h

    total_savings = simulations.values.sum(0.to_d) do |sim|
      savings = sim[:interest_savings].to_d
      next savings if sim[:currency] == family.currency

      begin
        Money.new(savings, sim[:currency]).exchange_to(family.currency).amount
      rescue Money::ConversionError, Money::Currency::UnknownCurrencyError
        savings
      end
    end

    {
      currency: family.currency,
      total_interest_savings: total_savings,
      total_interest_savings_money: Money.new(total_savings, family.currency),
      by_account_id: simulations
    }
  end

  def initialize(card_or_account = nil, credit_card: nil, apr: nil, minimum_payment: nil, min_payment_rate: DEFAULT_MIN_RATE)
    target = credit_card || card_or_account
    if target.is_a?(Account)
      @account = target
      @credit_card = target.credit_card
    else
      @credit_card = target
      @account = target&.account
    end
    @balance = [ @account&.balance.to_d || 0.to_d, 0.to_d ].max
    @currency = @account&.currency || "PYG"
    @apr = (apr || @credit_card&.apr || 0).to_d
    @minimum_payment = minimum_payment || @credit_card&.minimum_payment
    @min_payment_rate = min_payment_rate.to_d
  end

  def simulate
    if @balance <= 0
      return empty_simulation
    end

    precision = @currency == "PYG" ? 0 : 2
    monthly_rate = (@apr / 100.to_d) / 12.to_d
    floor = configured_floor

    remaining = @balance
    min_months = 0
    min_total_interest = 0.to_d
    min_total_paid = 0.to_d
    first_min_payment = nil
    reached_cap = false

    while remaining.positive?
      min_months += 1
      interest = (remaining * monthly_rate).round(precision)
      suggested = [ (remaining * @min_payment_rate).round(precision), floor ].max

      # Guard against negative amortization / infinite loop when minimum <= monthly interest
      if min_months == 1 && suggested <= interest && monthly_rate.positive?
        reached_cap = true
      end

      max_allowed = reached_cap ? TRAPPED_CAP_MONTHS : MAX_MONTHS
      if min_months > max_allowed
        min_months = max_allowed
        reached_cap = true
        break
      end

      payment = [ remaining + interest, suggested ].min
      first_min_payment ||= payment

      principal = payment - interest
      remaining = [ remaining - principal, 0.to_d ].max
      min_total_interest += interest
      min_total_paid += payment
    end

    {
      balance: @balance,
      currency: @currency,
      apr: @apr.to_f,
      full_payment: {
        months: 1,
        monthly_payment: @balance,
        monthly_payment_formatted: format_money(@balance),
        total_interest: 0.to_d,
        total_interest_formatted: format_money(0),
        total_paid: @balance,
        total_paid_formatted: format_money(@balance)
      },
      minimum_payment: {
        months: min_months,
        initial_payment: first_min_payment || 0.to_d,
        initial_payment_formatted: format_money(first_min_payment || 0),
        total_interest: min_total_interest,
        total_interest_formatted: format_money(min_total_interest),
        total_paid: min_total_paid,
        total_paid_formatted: format_money(min_total_paid),
        reached_cap: reached_cap
      },
      interest_savings: min_total_interest,
      interest_savings_formatted: format_money(min_total_interest),
      months_saved: [ min_months - 1, 0 ].max,
      minimum_months: min_months,
      minimum_interest: min_total_interest,
      minimum_total_paid: min_total_paid
    }
  end

  alias_method :call, :simulate

  private

    def configured_floor
      if @minimum_payment.present? && @minimum_payment.to_d.positive?
        @minimum_payment.to_d
      else
        @currency == "PYG" ? BigDecimal("50000") : BigDecimal("25")
      end
    end

    def empty_simulation
      {
        balance: 0.to_d,
        currency: @currency,
        apr: @apr.to_f,
        full_payment: {
          months: 0,
          monthly_payment: 0.to_d,
          monthly_payment_formatted: format_money(0),
          total_interest: 0.to_d,
          total_interest_formatted: format_money(0),
          total_paid: 0.to_d,
          total_paid_formatted: format_money(0)
        },
        minimum_payment: {
          months: 0,
          initial_payment: 0.to_d,
          initial_payment_formatted: format_money(0),
          total_interest: 0.to_d,
          total_interest_formatted: format_money(0),
          total_paid: 0.to_d,
          total_paid_formatted: format_money(0),
          reached_cap: false
        },
        interest_savings: 0.to_d,
        interest_savings_formatted: format_money(0),
        months_saved: 0,
        minimum_months: 0,
        minimum_interest: 0.to_d,
        minimum_total_paid: 0.to_d
      }
    end

    def format_money(amount)
      Money.new(amount, @currency).format
    rescue Money::Currency::UnknownCurrencyError
      "#{@currency} #{amount.to_f}"
    end
end
