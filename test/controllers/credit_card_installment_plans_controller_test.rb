# frozen_string_literal: true

require "test_helper"

class CreditCardInstallmentPlansControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    sign_in @user
    @account = accounts(:credit_card)
    @credit_card = @account.credit_card
  end

  test "creates installment plan on credit card account" do
    post credit_card_installment_plans_path(@account), params: {
      installment_plan: {
        description: "Shopping del Sol - TV",
        total_amount: 3_000_000,
        currency: "PYG",
        total_installments: 6,
        start_date: Date.current.iso8601
      }
    }

    assert_redirected_to credit_cards_path
    assert_equal "Compra en cuotas registrada.", flash[:notice]

    @credit_card.reload
    assert_equal 1, @credit_card.installment_plans.size
    plan = @credit_card.installment_plans.first
    assert_equal "Shopping del Sol - TV", plan.merchant
    assert_equal 6, plan.installments_count
    assert_equal 500_000.0, plan.installment_amount
  end

  test "updates and destroys installment plan" do
    plan = @credit_card.add_installment_plan!(
      merchant: "Nissei",
      total_amount: 1_200_000,
      currency: "PYG",
      installments_count: 4,
      paid_installments: 0,
      start_date: Date.current.iso8601
    )

    patch credit_card_installment_plan_path(@account, plan.id), params: {
      installment_plan: { paid_installments: 2 }
    }
    assert_redirected_to credit_cards_path
    assert_equal 2, @credit_card.reload.find_installment_plan(plan.id).paid_installments

    delete credit_card_installment_plan_path(@account, plan.id)
    assert_redirected_to credit_cards_path
    assert_nil @credit_card.reload.find_installment_plan(plan.id)
  end

  test "returns JSON error when creating invalid plan" do
    post credit_card_installment_plans_path(@account),
         params: { installment_plan: { merchant: "", total_amount: 0, installments_count: 0 } },
         as: :json

    assert_response :unprocessable_entity
    body = JSON.parse(response.body)
    assert body["error"].present?
  end

  test "blocks unauthorized family member from modifying non-writable card" do
    other_member = users(:family_member)
    other_member.update!(family: families(:empty))
    sign_in other_member

    post credit_card_installment_plans_path(@account),
         params: { installment_plan: { merchant: "Test", total_amount: 1000, installments_count: 2 } }

    assert_response :not_found
  end
end
