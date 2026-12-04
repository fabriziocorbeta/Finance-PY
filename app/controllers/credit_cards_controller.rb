# frozen_string_literal: true

class CreditCardsController < ApplicationController
  include AccountableResource

  permitted_accountable_attributes(
    :id,
    :available_credit,
    :credit_limit,
    :minimum_payment,
    :apr,
    :annual_fee,
    :expiration_date,
    :closing_day,
    :due_day,
    :issuer_code,
    :card_network,
    :card_theme,
    :wallet_card_name,
    :usage_label,
    :usage_label_type,
    :show_chip
  )

  def index
    @credit_card_accounts = Current.user.accessible_accounts
      .visible
      .for_financial_scope(Current.active_financial_scope)
      .where(accountable_type: "CreditCard")
      .includes(:accountable)
      .alphabetically
      .to_a

    @selected_horizon = [ 6, 12 ].include?(params[:horizon].to_i) ? params[:horizon].to_i : 12

    @cycles_by_account_id = {}
    @payoff_by_account_id = {}
    @totals_by_currency = Hash.new { |h, k| h[k] = { debt: 0.to_d, limit: 0.to_d, available: 0.to_d } }

    total_debt_family = 0.to_d
    total_limit_family = 0.to_d
    total_available_family = 0.to_d

    foreign_currencies = @credit_card_accounts.map(&:currency).compact.uniq.reject { |c| c == Current.family.currency }
    @batch_fx_rates = foreign_currencies.any? ? ExchangeRate.rates_for(foreign_currencies, to: Current.family.currency) : {}

    @credit_card_accounts.each do |account|
      cc = account.credit_card
      next unless cc

      @cycles_by_account_id[account.id] = cc.statement_cycle
      @payoff_by_account_id[account.id] = CreditCard::PayoffSimulator.new(cc).simulate

      debt = [ account.balance.to_d, 0.to_d ].max
      limit = cc.credit_limit.to_d
      available = cc.calculated_available_credit_money&.amount.to_d

      @totals_by_currency[account.currency][:debt] += debt
      @totals_by_currency[account.currency][:limit] += limit
      @totals_by_currency[account.currency][:available] += available

      total_debt_family += convert_to_family_currency(debt, account.currency)
      total_limit_family += convert_to_family_currency(limit, account.currency)
      total_available_family += convert_to_family_currency(available, account.currency)
    end

    @total_debt_money = Money.new(total_debt_family, Current.family.currency)
    @total_limit_money = Money.new(total_limit_family, Current.family.currency)
    @total_available_money = Money.new(total_available_family, Current.family.currency)
    @overall_utilization = total_limit_family.positive? ? ((total_debt_family / total_limit_family) * 100).round(1).to_f : 0.0

    @installment_projection = CreditCard::InstallmentProjector.for_family(
      Current.family,
      user: Current.user,
      months: @selected_horizon
    )
    @family_installment_wall = @installment_projection
    @payoff_summary = CreditCard::PayoffSimulator.for_family(Current.family, user: Current.user)
    @checking_accounts = Current.user.accessible_accounts.visible.for_financial_scope(Current.active_financial_scope).where(accountable_type: "Depository").alphabetically.to_a
    @bank_catalog = BankCatalog.all

    upcoming_closing = @cycles_by_account_id.values.select(&:configured?).min_by { |c| c.days_until_closing || 999 }
    upcoming_due = @cycles_by_account_id.values.select { |c| c.next_due_date.present? }.min_by { |c| c.days_until_due || 999 }
    monthly_inst_num = @installment_projection[:months].first&.dig(:total) || 0.to_d

    @wallet_totals = {
      total_limit: @total_limit_money,
      total_used: @total_debt_money,
      next_closing_label: upcoming_closing ? "Cierra #{I18n.l(upcoming_closing.current_cycle_end, format: :short)}" : nil,
      next_due_label: upcoming_due&.next_due_date ? "Vence #{I18n.l(upcoming_due.next_due_date, format: :short)}" : nil,
      monthly_installments: Money.new(monthly_inst_num, Current.family.currency)
    }
  end

  private

    def convert_to_family_currency(amount, currency)
      return amount if currency.blank? || currency == Current.family.currency

      amount * (@batch_fx_rates&.[](currency) || 1)
    end
end
