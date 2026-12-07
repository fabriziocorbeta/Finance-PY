class UI::Account::Chart < ApplicationComponent
  attr_reader :account

  def initialize(account:, period: nil, view: nil)
    @account = account
    @period = period
    @view = view
  end

  def period
    @period ||= Period.last_30_days
  end

  def holdings_value_money
    account.balance_money - account.cash_balance_money
  end

  def view_balance_money
    case view
    when "balance"
      account.balance_money
    when "holdings_balance"
      holdings_value_money
    when "cash_balance"
      account.cash_balance_money
    end
  end

  def title
    case account.accountable_type
    when "Investment", "Crypto"
      case view
      when "balance"
        "Total account value"
      when "holdings_balance"
        "Holdings value"
      when "cash_balance"
        "Cash value"
      end
    when "Property", "Vehicle"
      "Estimated #{account.accountable_type.humanize.downcase} value"
    when "CreditCard", "OtherLiability"
      "Debt balance"
    when "Loan"
      "Remaining principal balance"
    else
      "Balance"
    end
  end

  def foreign_currency?
    account.currency != account.family.currency
  end

  def converted_balance_money
    converted_money(view_balance_money)
  end

  def converted_money(money)
    return nil unless foreign_currency? && money

    money.exchange_to(account.family.currency)
  rescue Money::ConversionError
    nil
  end

  def investment_summary_items
    return [] unless account.investment?

    [
      {
        key: :total,
        label: I18n.t("investments.chart_summary.total", default: "Total"),
        money: account.balance_money,
        converted: converted_money(account.balance_money),
        highlight: false
      },
      {
        key: :liquid,
        label: I18n.t("investments.chart_summary.liquid_amount", default: "Monto líquido"),
        money: account.cash_balance_money,
        converted: converted_money(account.cash_balance_money),
        highlight: true
      },
      {
        key: :invested,
        label: I18n.t("investments.chart_summary.invested", default: "Invertido"),
        money: holdings_value_money,
        converted: converted_money(holdings_value_money),
        highlight: false
      }
    ]
  end

  def view
    @view ||= "balance"
  end

  def series
    account.balance_series(period: period, view: view)
  end

  def trend
    series.trend
  end

  def comparison_label
    start_date = series.start_date
    return period.comparison_label if start_date.blank?

    if start_date > period.start_date
      "vs. available history"
    else
      period.comparison_label
    end
  end
end
