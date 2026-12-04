# frozen_string_literal: true

require "test_helper"

class CreditCard::PayoffSimulatorTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @user = users(:family_admin)
  end

  test "returns empty simulation when balance is zero" do
    account = create_card_account(balance: 0, currency: "PYG", apr: 36)
    sim = CreditCard::PayoffSimulator.for_card(account)

    assert_equal 0.to_d, sim[:balance]
    assert_equal 0, sim[:full_payment][:months]
    assert_equal 0, sim[:minimum_payment][:months]
    assert_equal 0.to_d, sim[:interest_savings]
  end

  test "simulates full payment vs minimum payment payoff in PYG" do
    account = create_card_account(balance: 2_000_000, currency: "PYG", apr: 36, minimum_payment: 100_000)
    sim = CreditCard::PayoffSimulator.for_card(account)

    assert_equal "PYG", sim[:currency]
    assert_equal 1, sim[:full_payment][:months]
    assert_equal 0.to_d, sim[:full_payment][:total_interest]
    assert_operator sim[:minimum_payment][:months], :>, 1
    assert_operator sim[:minimum_payment][:total_interest], :>, 0
    assert_equal sim[:minimum_payment][:total_interest], sim[:interest_savings]
    assert_not sim[:minimum_payment][:reached_cap]
  end

  test "caps simulation when APR exceeds minimum payment causing negative amortization trap" do
    account = create_card_account(balance: 1_000_000, currency: "PYG", apr: 120, minimum_payment: 50_000)
    sim = CreditCard::PayoffSimulator.for_card(account)

    assert sim[:minimum_payment][:reached_cap]
    assert_equal CreditCard::PayoffSimulator::TRAPPED_CAP_MONTHS, sim[:minimum_payment][:months]
  end

  test "for_family aggregates savings filtered by financial_scope" do
    @family.update!(currency: "PYG")
    personal_card = create_card_account(balance: 1_000_000, currency: "PYG", apr: 24, minimum_payment: 100_000, financial_scope: "personal")
    business_card = create_card_account(balance: 3_000_000, currency: "PYG", apr: 24, minimum_payment: 150_000, financial_scope: "business")

    personal_summary = CreditCard::PayoffSimulator.for_family(@family, user: @user, financial_scope: "personal")
    assert personal_summary[:by_account_id].key?(personal_card.id)
    assert_not personal_summary[:by_account_id].key?(business_card.id)

    business_summary = CreditCard::PayoffSimulator.for_family(@family, user: @user, financial_scope: "business")
    assert business_summary[:by_account_id].key?(business_card.id)
    assert_not business_summary[:by_account_id].key?(personal_card.id)
  end

  private

    def create_card_account(balance:, currency:, apr:, minimum_payment: nil, financial_scope: "personal")
      @family.accounts.create!(
        owner: @user,
        name: "TC Payoff #{SecureRandom.hex(3)}",
        balance: balance,
        currency: currency,
        financial_scope: financial_scope,
        accountable: CreditCard.new(apr: apr, minimum_payment: minimum_payment)
      )
    end
end
