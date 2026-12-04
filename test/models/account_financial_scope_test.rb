# frozen_string_literal: true

require "test_helper"

class AccountFinancialScopeTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @user = users(:family_admin)
  end

  test "validates financial_scope inclusion and exposes predicate helpers" do
    personal = @family.accounts.create!(
      owner: @user,
      name: "Personal Checking",
      balance: 1_000,
      currency: "USD",
      financial_scope: "personal",
      accountable: Depository.new
    )
    business = @family.accounts.create!(
      owner: @user,
      name: "Business Checking",
      balance: 5_000,
      currency: "USD",
      financial_scope: "business",
      accountable: Depository.new
    )

    assert personal.personal_scope?
    assert_not personal.business_scope?
    assert business.business_scope?
    assert_not business.personal_scope?

    invalid = @family.accounts.build(
      owner: @user,
      name: "Invalid Scope",
      balance: 0,
      currency: "USD",
      financial_scope: "unknown",
      accountable: Depository.new
    )
    assert_not invalid.valid?
    assert invalid.errors[:financial_scope].any?
  end

  test "for_financial_scope filters personal, business, and all" do
    personal = @family.accounts.create!(
      owner: @user, name: "Personal Scope Acc", balance: 100, currency: "USD",
      financial_scope: "personal", accountable: Depository.new
    )
    business = @family.accounts.create!(
      owner: @user, name: "Business Scope Acc", balance: 200, currency: "USD",
      financial_scope: "business", accountable: Depository.new
    )

    assert_includes @family.accounts.for_financial_scope("personal"), personal
    assert_not_includes @family.accounts.for_financial_scope("personal"), business

    assert_includes @family.accounts.for_financial_scope("business"), business
    assert_not_includes @family.accounts.for_financial_scope("business"), personal

    assert_includes @family.accounts.for_financial_scope("all"), personal
    assert_includes @family.accounts.for_financial_scope("all"), business
  end

  test "Family#sync_inventory_account! marks Mercaderia account as business scope" do
    @family.update!(business_mode_enabled: true)
    @family.sync_inventory_account!

    inventory_account = @family.accounts.find_by!(name: "Mercadería", accountable_type: "OtherAsset")
    assert_equal "business", inventory_account.financial_scope
    assert inventory_account.business_scope?

    # Even if an existing Mercadería account was personal, sync upgrades it to business
    inventory_account.update!(financial_scope: "personal")
    @family.sync_inventory_account!
    assert_equal "business", inventory_account.reload.financial_scope
  end

  test "CreditCard usage_label_type change to business or personal syncs account financial_scope" do
    account = @family.accounts.create!(
      owner: @user,
      name: "Corporativa Itaú",
      balance: 0,
      currency: "PYG",
      financial_scope: "personal",
      accountable: CreditCard.new(usage_label_type: "daily")
    )

    account.credit_card.update!(usage_label_type: "business")
    assert_equal "business", account.reload.financial_scope

    account.credit_card.update!(usage_label_type: "personal")
    assert_equal "personal", account.reload.financial_scope
  end
end
