# frozen_string_literal: true

require "test_helper"

class CreditCard::InstallmentProjectorTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @user = users(:family_admin)
  end

  test "projects remaining installments across horizon months for a single card" do
    account = create_card_account(name: "Itaú Oro", currency: "PYG")
    card = account.credit_card

    card.add_installment_plan!(
      merchant: "Nissei",
      total_amount: 1_200_000,
      currency: "PYG",
      installments_count: 4,
      paid_installments: 1,
      start_date: "2026-05-10"
    )

    projection = CreditCard::InstallmentProjector.for_card(
      card,
      months: 6,
      start_date: Date.new(2026, 6, 1)
    )

    assert_equal 6, projection[:horizon_months]
    assert_equal 1, projection[:active_plans_count]
    assert_equal 900_000.to_d, projection[:totals_by_currency]["PYG"]

    # Remaining 3 installments fall in Jun, Jul, Aug 2026
    jun = projection[:months].find { |m| m[:month] == "2026-06" }
    jul = projection[:months].find { |m| m[:month] == "2026-07" }
    aug = projection[:months].find { |m| m[:month] == "2026-08" }
    sep = projection[:months].find { |m| m[:month] == "2026-09" }

    assert_equal 300_000.to_d, jun[:totals_by_currency]["PYG"]
    assert_equal 2, jun[:items].first[:installment_number]
    assert_equal 300_000.to_d, jul[:totals_by_currency]["PYG"]
    assert_equal 300_000.to_d, aug[:totals_by_currency]["PYG"]
    assert_equal 0, sep[:items].size
  end

  test "for_family respects financial_scope isolation and caps horizon at MAX_MONTHS" do
    personal_acc = create_card_account(name: "Personal Card", currency: "PYG", financial_scope: "personal")
    business_acc = create_card_account(name: "Business Card", currency: "PYG", financial_scope: "business")

    personal_acc.credit_card.add_installment_plan!(
      merchant: "Superseis",
      total_amount: 600_000,
      currency: "PYG",
      installments_count: 3,
      start_date: "2026-06-01"
    )
    business_acc.credit_card.add_installment_plan!(
      merchant: "Proveedor S.A.",
      total_amount: 1_500_000,
      currency: "PYG",
      installments_count: 3,
      start_date: "2026-06-01"
    )

    personal_proj = CreditCard::InstallmentProjector.for_family(
      @family,
      user: @user,
      months: 30,
      start_date: Date.new(2026, 6, 1),
      financial_scope: "personal"
    )
    assert_equal CreditCard::InstallmentProjector::MAX_MONTHS, personal_proj[:horizon_months]
    assert_equal 600_000.to_d, personal_proj[:totals_by_currency]["PYG"]

    business_proj = CreditCard::InstallmentProjector.for_family(
      @family,
      user: @user,
      months: 6,
      start_date: Date.new(2026, 6, 1),
      financial_scope: "business"
    )
    assert_equal 1_500_000.to_d, business_proj[:totals_by_currency]["PYG"]
  end

  private

    def create_card_account(name:, currency:, financial_scope: "personal")
      @family.accounts.create!(
        owner: @user,
        name: name,
        balance: 0,
        currency: currency,
        financial_scope: financial_scope,
        accountable: CreditCard.new
      )
    end
end
