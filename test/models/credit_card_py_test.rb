# frozen_string_literal: true

require "test_helper"

class CreditCardPyTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @user = users(:family_admin)
  end

  test "validates closing_day, due_day, credit_limit, issuer_code, card_network, card_theme and usage_label_type" do
    card = CreditCard.new

    assert card.valid?

    card.closing_day = 0
    assert_not card.valid?
    assert card.errors[:closing_day].any?

    card.closing_day = 32
    assert_not card.valid?

    card.closing_day = 15
    card.due_day = 35
    assert_not card.valid?
    assert card.errors[:due_day].any?

    card.due_day = 5
    card.credit_limit = -100
    assert_not card.valid?
    assert card.errors[:credit_limit].any?

    card.credit_limit = 10_000_000
    card.issuer_code = "invalid_bank"
    assert_not card.valid?
    assert card.errors[:issuer_code].any?

    card.issuer_code = "  ITAU_PY "
    card.card_network = " VISA "
    card.card_theme = " OBSIDIAN "
    card.usage_label_type = " BUSINESS "
    assert card.valid?
    assert_equal "itau_py", card.issuer_code
    assert_equal "visa", card.card_network
    assert_equal "obsidian", card.card_theme
    assert_equal "business", card.usage_label_type
  end

  test "computes credit_limit_money, used_credit_money, calculated_available_credit_money and utilization_percentage" do
    account = create_card_account(balance: 2_500_000, currency: "PYG", credit_limit: 10_000_000)
    card = account.credit_card

    assert_equal Money.new(10_000_000, "PYG"), card.credit_limit_money
    assert_equal Money.new(2_500_000, "PYG"), card.used_credit_money
    assert_equal Money.new(7_500_000, "PYG"), card.calculated_available_credit_money
    assert_equal 25.0, card.utilization_percentage
  end

  test "calculated_available_credit_money clamps to zero when over limit and falls back to available_credit" do
    over_limit = create_card_account(balance: 12_000_000, currency: "PYG", credit_limit: 10_000_000)
    assert_equal Money.new(0, "PYG"), over_limit.credit_card.calculated_available_credit_money
    assert_equal 120.0, over_limit.credit_card.utilization_percentage

    legacy = create_card_account(balance: 1_000, currency: "USD", credit_limit: nil, available_credit: 4_000)
    assert_equal Money.new(4_000, "USD"), legacy.credit_card.calculated_available_credit_money
    assert_equal 20.0, legacy.credit_card.utilization_percentage
  end

  test "record_usage_label_change tracks history transitions with ended_at" do
    Current.session = Struct.new(:user, :active_impersonator_session).new(@user, nil)
    account = create_card_account(balance: 0, currency: "PYG", credit_limit: 5_000_000)
    card = account.credit_card

    card.update!(usage_label: "Supermercados", usage_label_type: "daily")
    assert_equal 1, card.usage_history.size
    first_entry = card.usage_history.first
    assert_equal "Supermercados", first_entry["label"]
    assert_equal "daily", first_entry["label_type"]
    assert_nil first_entry["ended_at"]
    assert_equal @user.display_name, first_entry["changed_by"]

    card.update!(usage_label: "Gastos Empresa", usage_label_type: "business")
    assert_equal 2, card.usage_history.size
    assert_not_nil card.usage_history.first["ended_at"]
    assert_equal "Gastos Empresa", card.usage_history.last["label"]
    assert_equal "business", card.usage_history.last["label_type"]
    assert_nil card.usage_history.last["ended_at"]
  ensure
    Current.reset
  end

  test "installment_plans CRUD validates inputs and calculates remaining_amount" do
    account = create_card_account(balance: 3_000_000, currency: "PYG", credit_limit: 10_000_000)
    card = account.credit_card

    plan = card.add_installment_plan!(
      merchant: "Nissei",
      description: "Monitor 4K",
      total_amount: 3_000_000,
      installments_count: 6,
      paid_installments: 1,
      start_date: "2026-12-01"
    )

    assert_not_nil plan.id
    assert_equal "Nissei", plan.merchant
    assert_equal "Monitor 4K", plan.description
    assert_equal "PYG", plan.currency
    assert_equal 6, plan.installments_count
    assert_equal 1, plan.paid_installments
    assert_equal 500_000.0, plan.installment_amount
    assert_equal 2_500_000.0, plan.remaining_amount
    assert_equal "active", plan.status
    assert_equal 1, card.active_installment_plans.size

    updated = card.update_installment_plan!(plan.id, paid_installments: 6)
    assert_equal "completed", updated.status
    assert_equal 0, card.active_installment_plans.size

    removed = card.remove_installment_plan!(plan.id)
    assert_equal plan.id, removed.id
    assert_empty card.reload.installment_plans
  end

  test "add_installment_plan! raises InstallmentPlanError on invalid attributes" do
    account = create_card_account(balance: 0, currency: "PYG", credit_limit: 5_000_000)
    card = account.credit_card

    assert_raises(CreditCard::InstallmentPlanError) do
      card.add_installment_plan!(merchant: "", total_amount: 100_000, installments_count: 3)
    end

    assert_raises(CreditCard::InstallmentPlanError) do
      card.add_installment_plan!(merchant: "Tupi", total_amount: 0, installments_count: 3)
    end

    assert_raises(CreditCard::InstallmentPlanError) do
      card.add_installment_plan!(merchant: "Tupi", total_amount: 100_000, installments_count: 121)
    end

    assert_raises(CreditCard::InstallmentPlanError) do
      card.add_installment_plan!(merchant: "Tupi", total_amount: 100_000, installments_count: 3, paid_installments: 5)
    end

    assert_raises(ActiveRecord::RecordNotFound) do
      card.remove_installment_plan!("non-existent-id")
    end
  end

  private

    def create_card_account(balance:, currency:, credit_limit:, available_credit: nil)
      @family.accounts.create!(
        owner: @user,
        name: "Tarjeta Test #{SecureRandom.hex(3)}",
        balance: balance,
        currency: currency,
        accountable: CreditCard.new(
          credit_limit: credit_limit,
          available_credit: available_credit,
          issuer_code: "itau_py",
          card_network: "visa"
        )
      )
    end
end
