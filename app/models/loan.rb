class Loan < ApplicationRecord
  include Accountable

  # See CreditCard's belongs_to :family comment.
  belongs_to :family, optional: true

  SUBTYPES = {
    "mortgage" => { short: "Mortgage", long: "Mortgage" },
    "student" => { short: "Student Loan", long: "Student Loan" },
    "auto" => { short: "Auto Loan", long: "Auto Loan" },
    "other" => { short: "Other Loan", long: "Other Loan" }
  }.freeze

  # French: constant total installment, interest share shrinks and principal
  # share grows each period (what monthly_payment computed below, always, for
  # every loan, before this column existed). German: constant principal
  # share (original_balance / term_months), interest charged on the
  # remaining balance -- so the total installment is highest on period 1 and
  # decreases every period after.
  AMORTIZATION_METHODS = %w[french german].freeze

  validates :subtype, inclusion: { in: SUBTYPES.keys }, allow_blank: true
  validates :amortization_method, inclusion: { in: AMORTIZATION_METHODS }, allow_blank: true
  validates :payment_due_day, numericality: { only_integer: true, in: 1..31 }, allow_nil: true
  validates :reminder_days_before, numericality: { only_integer: true, in: 0..30 }, allow_nil: true

  def german_amortization?
    amortization_method == "german"
  end

  # For a French loan this is the (constant) installment. For a German loan
  # there is no single constant installment -- this returns the first and
  # highest one; see #tabs/_overview for the "decreases every period" hint
  # shown alongside it.
  def monthly_payment
    return nil if term_months.nil? || interest_rate.nil? || rate_type.nil? || rate_type != "fixed"
    return Money.new(0, account.currency) if account.loan.original_balance.amount.zero? || term_months.zero?

    german_amortization? ? first_installment_amount : french_monthly_payment
  end

  def original_balance
    Money.new(account.first_valuation_amount, account.currency)
  end

  def recalculation
    @recalculation ||= Loan::Recalculator.new(self).calculate
  end

  def recalculate!
    @recalculation = Loan::Recalculator.new(self).recalculate!
  end

  def next_due_date(reference_date = Date.current)
    return nil unless payment_due_day.present?

    day_in_month = [ payment_due_day, reference_date.end_of_month.day ].min
    candidate = Date.new(reference_date.year, reference_date.month, day_in_month)
    return candidate if candidate >= reference_date

    next_month = reference_date.next_month
    Date.new(next_month.year, next_month.month, [ payment_due_day, next_month.end_of_month.day ].min)
  end

  def days_until_due(reference_date = Date.current)
    due = next_due_date(reference_date)
    return nil unless due

    (due - reference_date).to_i
  end

  def reminder_due_soon?(reference_date = Date.current)
    return false unless reminder_enabled? && payment_due_day.present?
    return false if recalculation.remaining_principal.amount <= 0

    days = days_until_due(reference_date)
    days.present? && days <= reminder_days_before.to_i
  end

  def reminder_due_today?(reference_date = Date.current)
    return false unless reminder_due_soon?(reference_date)
    return false if last_reminder_sent_on == reference_date

    days_until_due(reference_date) == reminder_days_before.to_i || days_until_due(reference_date).zero?
  end

  def reminder_payload(reference_date = Date.current)
    due = next_due_date(reference_date)
    days = days_until_due(reference_date)
    summary = recalculation
    installment = summary.recalculated_monthly_payment || monthly_payment || summary.remaining_principal

    when_text = case days
    when 0 then "vence hoy"
    when 1 then "vence mañana"
    else "vence en #{days} días (#{due&.strftime('%d/%m')})"
    end

    {
      title: "Recordatorio de pago: #{account.name}",
      body: "Tu cuota de #{installment.format} #{when_text}. Saldo restante: #{summary.remaining_principal.format}.",
      url: "/accounts/#{account.id}",
      tag: "loan-reminder-#{id}-#{due&.iso8601}",
      due_date: due&.iso8601,
      days_until_due: days
    }
  end

  class << self
    def color
      "#D444F1"
    end

    def icon
      "hand-coins"
    end

    def classification
      "liability"
    end
  end

  private
    def french_monthly_payment
      principal = account.loan.original_balance.amount
      monthly_rate = (interest_rate / 100.0) / 12.0

      payment = if monthly_rate.zero?
        principal / term_months
      else
        (principal * monthly_rate * (1 + monthly_rate)**term_months) / ((1 + monthly_rate)**term_months - 1)
      end

      Money.new(payment.round, account.currency)
    end

    def first_installment_amount
      principal = account.loan.original_balance.amount
      monthly_rate = (interest_rate / 100.0) / 12.0

      principal_share = principal / term_months
      first_interest = principal * monthly_rate

      Money.new((principal_share + first_interest).round, account.currency)
    end
end
