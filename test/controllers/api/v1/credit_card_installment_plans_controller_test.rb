# frozen_string_literal: true

require "test_helper"

class Api::V1::CreditCardInstallmentPlansControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    @other_family_user = users(:family_member)
    @other_family_user.update!(family: families(:empty))

    @user.api_keys.active.destroy_all
    @read_key = ApiKey.create!(
      user: @user,
      name: "Read Key",
      scopes: [ "read" ],
      source: "web",
      display_key: "cc_read_#{SecureRandom.hex(8)}"
    )
    @write_key = ApiKey.create!(
      user: @user,
      name: "Write Key",
      scopes: [ "read_write" ],
      source: "mobile",
      display_key: "cc_write_#{SecureRandom.hex(8)}"
    )
    @other_key = ApiKey.create!(
      user: @other_family_user,
      name: "Other Family Key",
      scopes: [ "read_write" ],
      source: "web",
      display_key: "cc_other_#{SecureRandom.hex(8)}"
    )

    [ @read_key, @write_key, @other_key ].each do |k|
      Redis.new.del("api_rate_limit:#{k.id}")
    end

    @card_account = accounts(:credit_card)
    @card_account.update!(currency: "PYG")
    @plan = @card_account.credit_card.add_installment_plan!(
      merchant: "Nissei",
      total_amount: 2_400_000,
      currency: "PYG",
      installments_count: 6,
      paid_installments: 1,
      start_date: Date.current.iso8601
    )
  end

  test "requires authentication" do
    get "/api/v1/accounts/#{@card_account.id}/installment_plans"
    assert_response :unauthorized
  end

  test "lists active installment plans and monthly projection with read scope" do
    get "/api/v1/accounts/#{@card_account.id}/installment_plans",
        params: { months: 6 },
        headers: { "X-Api-Key" => @read_key.plain_key }

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 1, body["data"].size
    assert_equal "Nissei", body["data"].first["merchant"]
    assert_equal 6, body["projection"]["horizon_months"]
    assert_equal 1, body["projection"]["active_plans_count"]
    assert_equal 2_000_000.0, body["projection"]["totals_by_currency"]["PYG"]
  end

  test "forbids create with read-only key and allows with read_write key" do
    post "/api/v1/accounts/#{@card_account.id}/installment_plans",
         params: { installment_plan: { merchant: "Tupi", total_amount: 1_200_000, installments_count: 3 } },
         headers: { "X-Api-Key" => @read_key.plain_key }
    assert_response :forbidden

    post "/api/v1/accounts/#{@card_account.id}/installment_plans",
         params: {
           installment_plan: {
             merchant: "Tupi",
             description: "Heladera",
             total_amount: 1_200_000,
             currency: "PYG",
             installments_count: 3
           }
         },
         headers: { "X-Api-Key" => @write_key.plain_key }
    assert_response :created
    body = JSON.parse(response.body)
    assert_equal "Tupi", body["data"]["merchant"]
    assert_equal 400_000.0, body["data"]["installment_amount"]
  end

  test "updates and deletes installment plan" do
    patch "/api/v1/accounts/#{@card_account.id}/installment_plans/#{@plan.id}",
          params: { installment_plan: { paid_installments: 6 } },
          headers: { "X-Api-Key" => @write_key.plain_key }
    assert_response :success
    assert_equal "completed", JSON.parse(response.body)["data"]["status"]

    delete "/api/v1/accounts/#{@card_account.id}/installment_plans/#{@plan.id}",
           headers: { "X-Api-Key" => @write_key.plain_key }
    assert_response :success
    assert_nil @card_account.credit_card.reload.find_installment_plan(@plan.id)
  end

  test "returns 404 for non-credit-card account or other family account" do
    get "/api/v1/accounts/#{accounts(:depository).id}/installment_plans",
        headers: { "X-Api-Key" => @read_key.plain_key }
    assert_response :not_found

    get "/api/v1/accounts/#{@card_account.id}/installment_plans",
        headers: { "X-Api-Key" => @other_key.plain_key }
    assert_response :not_found
  end
end
