# frozen_string_literal: true

require "test_helper"

class CreditCard::StatementCycleCalculatorTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @user = users(:family_admin)
  end

  test "clamps closing_day 31 in february non-leap and leap years and short months" do
    account = create_card_account(closing_day: 31, due_day: 10)
    card = account.credit_card

    # Non-leap February 2025 (28 days)
    calc_feb_2025 = CreditCard::StatementCycleCalculator.new(card, reference_date: Date.new(2025, 2, 15))
    assert_equal Date.new(2025, 2, 1), calc_feb_2025.current_cycle_start
    assert_equal Date.new(2025, 2, 28), calc_feb_2025.current_cycle_end
    assert_equal 13, calc_feb_2025.days_until_closing

    # Leap February 2024 (29 days)
    calc_feb_2024 = CreditCard::StatementCycleCalculator.new(card, reference_date: Date.new(2024, 2, 29))
    assert_equal Date.new(2024, 2, 1), calc_feb_2024.current_cycle_start
    assert_equal Date.new(2024, 2, 29), calc_feb_2024.current_cycle_end
    assert_equal 0, calc_feb_2024.days_until_closing

    # After closing on April 30 -> next cycle closes May 31
    calc_apr = CreditCard::StatementCycleCalculator.new(card, reference_date: Date.new(2026, 4, 30))
    assert_equal Date.new(2026, 4, 30), calc_apr.current_cycle_end

    calc_may = CreditCard::StatementCycleCalculator.new(card, reference_date: Date.new(2026, 5, 1))
    assert_equal Date.new(2026, 5, 1), calc_may.current_cycle_start
    assert_equal Date.new(2026, 5, 31), calc_may.current_cycle_end
  end

  test "best_day_advice reflects post-closing window, near-closing warning, and mid-cycle" do
    account = create_card_account(closing_day: 15, due_day: 5)
    card = account.credit_card

    # 1 day after closing (day 16 -> start of new cycle) => best window
    advice_best = CreditCard::StatementCycleCalculator.new(card, reference_date: Date.new(2026, 6, 16)).best_day_advice
    assert_equal true, advice_best[:is_best_window]
    assert_equal 16, advice_best[:best_day_of_month]
    assert_includes advice_best[:message], "Excelente momento para comprar"

    # 2 days before closing (day 13) => wait recommendation
    advice_wait = CreditCard::StatementCycleCalculator.new(card, reference_date: Date.new(2026, 6, 13)).best_day_advice
    assert_equal false, advice_wait[:is_best_window]
    assert_equal 2, advice_wait[:days_until_closing]
    assert_includes advice_wait[:message], "Si podés esperar"

    # Mid-cycle (day 1) => days remaining message
    advice_mid = CreditCard::StatementCycleCalculator.new(card, reference_date: Date.new(2026, 6, 1)).best_day_advice
    assert_equal false, advice_mid[:is_best_window]
    assert_equal 14, advice_mid[:days_until_closing]
    assert_includes advice_mid[:message], "Faltan 14 días para el cierre"
  end

  test "returns unconfigured defaults when closing_day is absent" do
    account = create_card_account(closing_day: nil, due_day: nil)
    calc = CreditCard::StatementCycleCalculator.new(account, reference_date: Date.new(2026, 6, 10))

    assert_not calc.configured?
    assert_nil calc.days_until_closing
    assert_nil calc.next_due_date
    assert_equal Date.new(2026, 6, 1), calc.current_cycle_start
    assert_equal Date.new(2026, 6, 30), calc.current_cycle_end
    assert_equal false, calc.best_day_to_buy?
  end

  test "calculates multi-currency cycle_spend_by_currency excluding transfers and calculates closed_statement_balance" do
    account = create_card_account(closing_day: 20, due_day: 5, currency: "PYG")

    # Current cycle: 2026-05-21 .. 2026-06-20
    create_tx(account, date: Date.new(2026, 6, 5), amount: 250_000, currency: "PYG", name: "Superseis")
    create_tx(account, date: Date.new(2026, 6, 6), amount: 50, currency: "USD", name: "Netflix")
    # Transfer inside cycle should be excluded from spend
    create_tx(account, date: Date.new(2026, 6, 7), amount: 100_000, currency: "PYG", name: "Transferencia", kind: "cc_payment")

    # Previous cycle: 2026-04-21 .. 2026-05-20
    create_tx(account, date: Date.new(2026, 5, 10), amount: 600_000, currency: "PYG", name: "Copetrol")
    # Payment after close of previous cycle (on 2026-05-25)
    create_tx(account, date: Date.new(2026, 5, 25), amount: -200_000, currency: "PYG", name: "Pago tarjeta", kind: "cc_payment")

    calc = CreditCard::StatementCycleCalculator.new(account, reference_date: Date.new(2026, 6, 10))
    spend = calc.cycle_spend_by_currency

    assert_equal Money.new(250_000, "PYG"), spend["PYG"]
    assert_equal Money.new(50, "USD"), spend["USD"]
    assert_equal Money.new(400_000, "PYG"), calc.closed_statement_balance
  end

  private

    def create_card_account(closing_day:, due_day:, currency: "PYG")
      @family.accounts.create!(
        owner: @user,
        name: "TC Cycle #{SecureRandom.hex(3)}",
        balance: 0,
        currency: currency,
        accountable: CreditCard.new(
          closing_day: closing_day,
          due_day: due_day,
          credit_limit: 10_000_000
        )
      )
    end

    def create_tx(account, date:, amount:, currency:, name:, kind: "standard")
      tx = Transaction.new(family: @family, kind: kind)
      account.entries.create!(
        date: date,
        amount: amount,
        currency: currency,
        name: name,
        entryable: tx
      )
    end
end
