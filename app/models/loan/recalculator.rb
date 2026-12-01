class Loan::Recalculator
  PaymentRow = Data.define(:date, :name, :principal_amount, :interest_amount, :total_amount, :remaining_balance, :source)

  Summary = Data.define(
    :original_principal,
    :remaining_principal,
    :total_principal_paid,
    :total_interest_paid,
    :payments_count,
    :distinct_payment_months,
    :remaining_months,
    :projected_remaining_months,
    :months_saved,
    :recalculated_monthly_payment,
    :progress_percentage,
    :last_payment_date,
    :last_payment_amount,
    :estimated_payoff_date,
    :payment_history
  )

  def initialize(loan)
    @loan = loan
    @account = loan.account
  end

  def recalculate!
    return calculate unless @account&.persisted?

    strategy = @account.linked? ? :reverse : :forward
    Balance::Materializer.new(@account, strategy: strategy).materialize_balances
    @account.reload
    calculate
  end

  def calculate
    currency = @account&.currency || @loan.family&.currency || "PYG"
    orig_amount = original_principal_amount
    entries = transaction_entries

    payments_total = 0.to_d
    charges_total = 0.to_d
    interest_total = 0.to_d
    running_balance = orig_amount
    history = []

    entries.each do |entry|
      if entry.amount.negative?
        principal_paid = entry.amount.abs
        payments_total += principal_paid
        running_balance = [ running_balance - principal_paid, 0.to_d ].max
        extra_lp = entry.entryable.respond_to?(:extra) ? entry.entryable.extra&.dig("loan_payment") : nil
        interest_paid = extra_lp&.dig("interest").to_d
        interest_total += interest_paid

        history << PaymentRow.new(
          date: entry.date,
          name: entry.name,
          principal_amount: Money.new(principal_paid, currency),
          interest_amount: Money.new(interest_paid, currency),
          total_amount: Money.new(principal_paid + interest_paid, currency),
          remaining_balance: Money.new(running_balance, currency),
          source: entry.source
        )
      elsif entry.amount.positive?
        charges_total += entry.amount
        running_balance += entry.amount
      end
    end

    remaining_amount = [ orig_amount - payments_total + charges_total, 0.to_d ].max
    payment_entries = entries.select { |e| e.amount.negative? }
    distinct_months = payment_entries.map { |e| [ e.date.year, e.date.month ] }.uniq.count

    remaining_months = @loan.term_months.present? ? [ @loan.term_months - distinct_months, 0 ].max : nil
    projected_months = compute_projected_remaining_months(orig_amount, remaining_amount)
    months_saved = if remaining_months && projected_months
      [ remaining_months - projected_months, 0 ].max
    end

    recalc_pmt = compute_recalculated_payment(remaining_amount, remaining_months, currency)
    progress = orig_amount.positive? ? ((orig_amount - remaining_amount) / orig_amount * 100.0).clamp(0.0, 100.0).round(1) : 0.0

    last_entry = payment_entries.last
    payoff_months = projected_months || remaining_months
    payoff_date = if remaining_amount <= 0
      last_entry&.date || Date.current
    elsif payoff_months && payoff_months.positive?
      (last_entry&.date || Date.current) + payoff_months.months
    end

    Summary.new(
      original_principal: Money.new(orig_amount, currency),
      remaining_principal: Money.new(remaining_amount, currency),
      total_principal_paid: Money.new(payments_total, currency),
      total_interest_paid: Money.new(interest_total, currency),
      payments_count: payment_entries.size,
      distinct_payment_months: distinct_months,
      remaining_months: remaining_months,
      projected_remaining_months: projected_months,
      months_saved: months_saved,
      recalculated_monthly_payment: recalc_pmt,
      progress_percentage: progress,
      last_payment_date: last_entry&.date,
      last_payment_amount: last_entry ? Money.new(last_entry.amount.abs, currency) : nil,
      estimated_payoff_date: payoff_date,
      payment_history: history.reverse
    )
  end

  private

    def original_principal_amount
      val = @loan.initial_balance.to_d
      return val if val.positive?

      @loan.original_balance.amount.to_d
    end

    def transaction_entries
      return [] unless @account&.persisted?

      @account.entries
        .where(entryable_type: "Transaction", excluded: false)
        .includes(:entryable)
        .order(date: :asc, created_at: :asc)
        .to_a
    end

    def compute_recalculated_payment(remaining_amount, remaining_months, currency)
      return nil if @loan.rate_type != "fixed" || @loan.interest_rate.nil? || remaining_months.nil?
      return Money.new(0, currency) if remaining_amount <= 0
      return Money.new(remaining_amount.round, currency) if remaining_months <= 0

      monthly_rate = (@loan.interest_rate.to_d / 100.0) / 12.0

      payment = if @loan.german_amortization?
        principal_share = remaining_amount / remaining_months
        next_interest = remaining_amount * monthly_rate
        principal_share + next_interest
      elsif monthly_rate.zero?
        remaining_amount / remaining_months
      else
        factor = (1.0 + monthly_rate)**remaining_months
        (remaining_amount * monthly_rate * factor) / (factor - 1.0)
      end

      Money.new(payment.round, currency)
    end

    def compute_projected_remaining_months(orig_amount, remaining_amount)
      return nil if @loan.term_months.nil? || @loan.term_months <= 0
      return 0 if remaining_amount <= 0
      return @loan.term_months if orig_amount <= 0

      if @loan.german_amortization?
        orig_principal_share = orig_amount / @loan.term_months
        return @loan.term_months if orig_principal_share <= 0

        (remaining_amount / orig_principal_share).ceil
      elsif @loan.rate_type == "fixed" && @loan.interest_rate.present?
        orig_pmt = @loan.monthly_payment&.amount.to_d
        return nil if orig_pmt <= 0

        monthly_rate = (@loan.interest_rate.to_d / 100.0) / 12.0
        return (remaining_amount / orig_pmt).ceil if monthly_rate.zero?

        monthly_interest = remaining_amount * monthly_rate
        return nil if orig_pmt <= monthly_interest

        (-Math.log(1.0 - (monthly_interest / orig_pmt)) / Math.log(1.0 + monthly_rate)).ceil
      end
    end
end
