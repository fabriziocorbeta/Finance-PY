require "test_helper"

class LoanTest < ActiveSupport::TestCase
  test "rejects invalid subtype" do
    loan = Loan.new(subtype: "invalid")

    assert_not loan.valid?
    assert_includes loan.errors[:subtype], "is not included in the list"
  end

  test "calculates correct monthly payment for fixed rate loan" do
    loan_account = Account.create! \
      family: families(:dylan_family),
      name: "Mortgage Loan",
      balance: 500000,
      currency: "USD",
      accountable: Loan.create!(
        family: families(:dylan_family),
        subtype: "mortgage",
        interest_rate: 3.5,
        term_months: 360,
        rate_type: "fixed"
      )

    assert_equal 2245, loan_account.loan.monthly_payment.amount
  end

  test "defaults to french amortization when not set" do
    loan = Loan.new
    assert_not loan.german_amortization?
  end

  test "rejects invalid amortization_method" do
    loan = Loan.new(amortization_method: "invalid")

    assert_not loan.valid?
    assert_includes loan.errors[:amortization_method], "is not included in the list"
  end

  # Sistema alemán: la cuota de capital es fija (principal / plazo) y el
  # interés se calcula sobre el saldo restante, así que la primera cuota es
  # la más alta y decrece cada período -- a diferencia del sistema francés,
  # donde la cuota total es siempre la misma. Con 120.000, 12 meses y 12%
  # anual (1% mensual): cuota de capital = 10.000, interés del primer
  # período = 120.000 * 0.01 = 1.200, primera cuota = 11.200.
  test "calculates the first (highest) installment for a german amortization loan" do
    loan_account = Account.create! \
      family: families(:dylan_family),
      name: "German System Loan",
      balance: 120_000,
      currency: "USD",
      accountable: Loan.create!(
        family: families(:dylan_family),
        subtype: "other",
        interest_rate: 12.0,
        term_months: 12,
        rate_type: "fixed",
        amortization_method: "german"
      )

    assert loan_account.loan.german_amortization?
    assert_equal 11_200, loan_account.loan.monthly_payment.amount
  end

  test "recalculates german loan from actual payment entries (Coomecipar scenario)" do
    loan_account = Account.create!(
      family: families(:dylan_family),
      name: "Préstamo Coomecipar",
      balance: 10_000_000,
      currency: "PYG",
      accountable: Loan.create!(
        family: families(:dylan_family),
        subtype: "other",
        interest_rate: 9.9,
        term_months: 18,
        rate_type: "fixed",
        amortization_method: "german",
        initial_balance: 10_000_000
      )
    )

    payments = [
      { date: Date.new(2026, 10, 25), principal: 555_556, interest: 48_822 },
      { date: Date.new(2026, 11, 15), principal: 555_556, interest: 53_795 },
      { date: Date.new(2026, 11, 15), principal: 40_649,  interest: 0 },
      { date: Date.new(2026, 11, 30), principal: 514_907, interest: 35_999 },
      { date: Date.new(2026, 11, 30), principal: 109_094, interest: 0 }
    ]

    payments.each do |p|
      loan_account.entries.create!(
        date: p[:date],
        name: "PAGO REALIZADO",
        amount: -p[:principal],
        currency: "PYG",
        entryable: Transaction.new(
          kind: "loan_payment",
          extra: { "loan_payment" => { "principal" => p[:principal], "interest" => p[:interest] } }
        )
      )
    end

    summary = loan_account.loan.recalculate!

    assert_equal 10_000_000, summary.original_principal.amount
    assert_equal 1_775_762, summary.total_principal_paid.amount
    assert_equal 138_616, summary.total_interest_paid.amount
    assert_equal 8_224_238, summary.remaining_principal.amount
    assert_equal 5, summary.payments_count
    assert_equal 2, summary.distinct_payment_months
    assert_equal 16, summary.remaining_months
    assert_equal 15, summary.projected_remaining_months
    assert_equal 1, summary.months_saved
    assert_equal 5, summary.payment_history.size
    assert summary.recalculated_monthly_payment.amount.positive?
  end

  test "recalculates french loan after extra principal payment" do
    loan_account = Account.create!(
      family: families(:dylan_family),
      name: "French Loan",
      balance: 100_000,
      currency: "USD",
      accountable: Loan.create!(
        family: families(:dylan_family),
        subtype: "other",
        interest_rate: 12.0,
        term_months: 12,
        rate_type: "fixed",
        amortization_method: "french",
        initial_balance: 100_000
      )
    )

    # Extra principal payment of 40,000 in month 1
    loan_account.entries.create!(
      date: Date.new(2026, 11, 1),
      name: "Extra payment",
      amount: -40_000,
      currency: "USD",
      entryable: Transaction.new(kind: "loan_payment")
    )

    summary = loan_account.loan.recalculate!

    assert_equal 60_000, summary.remaining_principal.amount
    assert_equal 11, summary.remaining_months
    assert summary.recalculated_monthly_payment.amount < loan_account.loan.monthly_payment.amount
    assert summary.projected_remaining_months < 11
  end

  test "computes next_due_date and reminder_due_today?" do
    loan_account = Account.create!(
      family: families(:dylan_family),
      name: "Coomecipar",
      balance: 8_224_238,
      currency: "PYG",
      accountable: Loan.create!(
        family: families(:dylan_family),
        subtype: "other",
        interest_rate: 9.9,
        term_months: 18,
        rate_type: "fixed",
        amortization_method: "german",
        initial_balance: 10_000_000,
        payment_due_day: 20,
        reminder_days_before: 3,
        reminder_enabled: true
      )
    )
    loan = loan_account.loan

    assert_equal Date.new(2026, 12, 20), loan.next_due_date(Date.new(2026, 12, 1))
    assert_equal Date.new(2027, 1, 20), loan.next_due_date(Date.new(2026, 12, 21))
    assert loan.reminder_due_today?(Date.new(2026, 12, 17))
    assert_not loan.reminder_due_today?(Date.new(2026, 12, 10))
  end
end
