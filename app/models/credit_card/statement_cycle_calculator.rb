# frozen_string_literal: true

class CreditCard::StatementCycleCalculator
  attr_reader :credit_card, :account, :reference_date

  def initialize(card_or_account = nil, credit_card: nil, reference_date: Date.current)
    target = credit_card || card_or_account
    if target.is_a?(Account)
      @account = target
      @credit_card = target.credit_card
    else
      @credit_card = target
      @account = target&.account
    end
    @reference_date = reference_date.to_date
  end

  def configured?
    credit_card&.closing_day.present?
  end

  def current_cycle_start
    return reference_date.beginning_of_month unless configured?

    closing_this_month = clamp_day(reference_date.year, reference_date.month, credit_card.closing_day)
    if reference_date <= closing_this_month
      prev_month = reference_date.prev_month
      clamp_day(prev_month.year, prev_month.month, credit_card.closing_day) + 1.day
    else
      closing_this_month + 1.day
    end
  end

  def current_cycle_end
    return reference_date.end_of_month unless configured?

    closing_this_month = clamp_day(reference_date.year, reference_date.month, credit_card.closing_day)
    if reference_date <= closing_this_month
      closing_this_month
    else
      next_month = reference_date.next_month
      clamp_day(next_month.year, next_month.month, credit_card.closing_day)
    end
  end

  def days_until_closing
    return nil unless configured?

    (current_cycle_end - reference_date).to_i
  end

  def next_due_date
    return nil unless credit_card&.due_day.present?

    candidate = clamp_day(reference_date.year, reference_date.month, credit_card.due_day)
    return candidate if candidate >= reference_date

    next_month = reference_date.next_month
    clamp_day(next_month.year, next_month.month, credit_card.due_day)
  end

  def days_until_due
    due = next_due_date
    return nil unless due

    (due - reference_date).to_i
  end

  alias_method :days_to_closing, :days_until_closing
  alias_method :days_to_due, :days_until_due

  # Returns a hash keyed by currency ISO code with Money values representing
  # non-transfer charges posted during the current open statement cycle.
  def cycle_spend_by_currency
    return {} unless account

    @cycle_spend_by_currency ||= begin
      rows = account.entries
        .visible
        .excluding_split_parents
        .where(entryable_type: "Transaction", excluded: false, date: current_cycle_start..current_cycle_end)
        .where("entries.amount > 0")
        .joins("INNER JOIN transactions ON transactions.id = entries.entryable_id")
        .where.not(transactions: { kind: Transaction::TRANSFER_KINDS })
        .group("entries.currency")
        .sum("entries.amount")

      result = rows.each_with_object({}) do |(currency_code, total), hash|
        code = currency_code.presence || account.currency
        hash[code] = Money.new(total.to_d, code)
      end

      if result.empty? && account.currency.present?
        result[account.currency] = Money.new(0, account.currency)
      end

      result
    end
  end

  # Estimates the unpaid balance from the immediately preceding closed cycle
  # (charges in previous cycle minus payments/credits posted after that cycle closed).
  def closed_statement_balance
    return nil unless account

    @closed_statement_balance ||= begin
      prev_end = current_cycle_start - 1.day
      prev_start = if configured?
        prev_prev_month = prev_end.prev_month
        clamp_day(prev_prev_month.year, prev_prev_month.month, credit_card.closing_day) + 1.day
      else
        prev_end.beginning_of_month
      end

      closed_charges = sum_entries_in_account_currency(
        date_range: prev_start..prev_end,
        positive_only: true
      )

      payments_since_close = sum_entries_in_account_currency(
        date_range: (prev_end + 1.day)..reference_date,
        negative_only: true
      )

      remaining = [ closed_charges - payments_since_close, 0.to_d ].max
      Money.new(remaining, account.currency)
    end
  end

  def best_day_advice
    unless configured?
      return {
        is_best_window: false,
        best_day_of_month: nil,
        days_until_closing: nil,
        next_closing_date: nil,
        estimated_days_to_pay: nil,
        message: "Configurá el día de cierre para calcular el mejor día para comprar."
      }
    end

    closing_day = credit_card.closing_day
    best_day = closing_day >= 31 ? 1 : closing_day + 1
    days_since_closing = (reference_date - current_cycle_start).to_i
    until_closing = days_until_closing
    is_best = days_since_closing.between?(0, 5)

    cycle_due_date = due_date_for_cycle_end(current_cycle_end)
    days_to_pay = cycle_due_date ? (cycle_due_date - reference_date).to_i : nil

    message = if is_best
      if days_to_pay
        "¡Excelente momento para comprar! Tu tarjeta cerró hace poco y tenés ~#{days_to_pay} días para pagar."
      else
        "¡Buen momento para comprar! Recién abrió tu ciclo (cierra el día #{closing_day})."
      end
    elsif until_closing <= 5
      "Si podés esperar #{until_closing + 1} día(s) (después del cierre el #{current_cycle_end.strftime('%d/%m')}), la compra pasa al próximo resumen."
    else
      "Faltan #{until_closing} días para el cierre (día #{closing_day}). Mejor día para comprar: día #{best_day}."
    end

    {
      is_best_window: is_best,
      best_day_of_month: best_day,
      days_until_closing: until_closing,
      next_closing_date: current_cycle_end,
      estimated_days_to_pay: days_to_pay,
      message: message
    }
  end

  def best_day_to_buy?
    best_day_advice[:is_best_window] == true
  end

  alias_method :best_day_to_buy, :best_day_to_buy?
  alias_method :current_cycle_totals, :cycle_spend_by_currency

  def closed_statement
    {
      total: closed_statement_balance,
      due_date: next_due_date
    }
  end

  def summary
    {
      configured: configured?,
      current_cycle_start: current_cycle_start,
      current_cycle_end: current_cycle_end,
      days_until_closing: days_until_closing,
      days_to_closing: days_until_closing,
      next_due_date: next_due_date,
      days_until_due: days_until_due,
      days_to_due: days_until_due,
      cycle_spend_by_currency: cycle_spend_by_currency,
      current_cycle_totals: cycle_spend_by_currency,
      closed_statement_balance: closed_statement_balance,
      closed_statement: closed_statement,
      best_day_advice: best_day_advice,
      best_day_to_buy: best_day_to_buy?
    }
  end

  alias_method :call, :summary

  private

    def clamp_day(year, month, day)
      max_day = Date.new(year, month, -1).day
      Date.new(year, month, [ day.to_i, max_day ].min)
    end

    def due_date_for_cycle_end(cycle_end)
      return nil unless credit_card.due_day.present?

      if credit_card.due_day > credit_card.closing_day
        clamp_day(cycle_end.year, cycle_end.month, credit_card.due_day)
      else
        next_m = cycle_end.next_month
        clamp_day(next_m.year, next_m.month, credit_card.due_day)
      end
    end

    def sum_entries_in_account_currency(date_range:, positive_only: false, negative_only: false)
      return 0.to_d if date_range.begin > date_range.end

      scope = account.entries
        .visible
        .excluding_split_parents
        .where(entryable_type: "Transaction", excluded: false, date: date_range)
        .joins("INNER JOIN transactions ON transactions.id = entries.entryable_id")

      if positive_only
        scope = scope.where("entries.amount > 0").where.not(transactions: { kind: Transaction::TRANSFER_KINDS })
      elsif negative_only
        scope = scope.where("entries.amount < 0")
      end

      grouped_sums = scope.group("entries.currency").sum("ABS(entries.amount)")
      return 0.to_d if grouped_sums.empty?

      foreign_currencies = grouped_sums.keys.compact.reject { |c| c == account.currency }
      rates = foreign_currencies.any? ? ExchangeRate.rates_for(foreign_currencies, to: account.currency) : {}

      grouped_sums.sum(0.to_d) do |currency_code, total_abs|
        code = currency_code.presence || account.currency
        amount = total_abs.to_d
        code == account.currency ? amount : amount * (rates[code] || 1)
      end
    end
end
