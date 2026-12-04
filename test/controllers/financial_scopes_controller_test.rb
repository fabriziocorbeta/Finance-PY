# frozen_string_literal: true

require "test_helper"

class FinancialScopesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @family = families(:empty)
    @family.update!(business_mode_enabled: true, currency: "USD")
    @user = users(:empty)
    sign_in @user

    @personal_cash = @family.accounts.create!(
      owner: @user,
      name: "Personal Cash",
      balance: 1_000,
      currency: "USD",
      financial_scope: "personal",
      accountable: Depository.new
    )
    @business_cash = @family.accounts.create!(
      owner: @user,
      name: "Business Cash",
      balance: 4_000,
      currency: "USD",
      financial_scope: "business",
      accountable: Depository.new
    )
    @business_card = @family.accounts.create!(
      owner: @user,
      name: "Business Card",
      balance: 500,
      currency: "USD",
      financial_scope: "business",
      accountable: CreditCard.new
    )
  end

  teardown do
    Current.reset
  end

  test "switches financial scope in session when business_mode_enabled is true" do
    patch financial_scope_path(scope: "business")
    assert_redirected_to root_path
    assert_equal "business", session[:financial_scope]

    patch financial_scope_path(scope: "personal")
    assert_redirected_to root_path
    assert_equal "personal", session[:financial_scope]

    patch financial_scope_path(scope: "all")
    assert_redirected_to root_path
    assert_equal "all", session[:financial_scope]
  end

  test "ignores invalid scope and ignores updates when business_mode_enabled is false" do
    patch financial_scope_path(scope: "invalid_scope")
    assert_redirected_to root_path
    assert_nil session[:financial_scope]

    @family.update!(business_mode_enabled: false)
    patch financial_scope_path(scope: "business")
    assert_redirected_to root_path
    assert_nil session[:financial_scope]
  end

  test "isolates BalanceSheet totals by active financial scope" do
    Current.financial_scope = "all"
    all_bs = BalanceSheet.new(@family, user: @user)
    assert_equal 5_000.to_d, all_bs.assets.total
    assert_equal 500.to_d, all_bs.liabilities.total
    assert_equal 4_500.to_d, all_bs.net_worth

    Current.financial_scope = "personal"
    personal_bs = BalanceSheet.new(@family, user: @user)
    assert_equal 1_000.to_d, personal_bs.assets.total
    assert_equal 0.to_d, personal_bs.liabilities.total
    assert_equal 1_000.to_d, personal_bs.net_worth

    Current.financial_scope = "business"
    business_bs = BalanceSheet.new(@family, user: @user)
    assert_equal 4_000.to_d, business_bs.assets.total
    assert_equal 500.to_d, business_bs.liabilities.total
    assert_equal 3_500.to_d, business_bs.net_worth
  end

  test "dashboard renders cleanly after switching to personal and business scope" do
    patch financial_scope_path(scope: "personal")
    get root_path
    assert_response :success

    patch financial_scope_path(scope: "business")
    get root_path
    assert_response :success
  end
end
