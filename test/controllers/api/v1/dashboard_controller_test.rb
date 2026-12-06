# frozen_string_literal: true

require "test_helper"

class Api::V1::DashboardControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    @family = @user.family
    @user.api_keys.active.destroy_all

    @auth = ApiKey.create!(
      user: @user,
      name: "Test Read Key",
      scopes: [ "read" ],
      display_key: "test_ro_#{SecureRandom.hex(8)}",
      source: "mobile"
    )

    Redis.new.del("api_rate_limit:#{@auth.id}")
  end

  test "includes converted_balance and converted_balance_cents on balance_sheet accounts" do
    @family.update!(currency: "PYG")
    ExchangeRate.create!(from_currency: "USD", to_currency: "PYG", date: Date.current, rate: 6300)
    takenos = @family.accounts.create!(
      owner: @user,
      name: "Takenos",
      balance: 58.21,
      currency: "USD",
      accountable: Investment.new
    )

    get "/api/v1/dashboard", headers: { "X-Api-Key" => @auth.display_key }

    assert_response :success
    body = JSON.parse(response.body)
    groups = body.dig("balance_sheet", "classification_groups") || []
    all_accounts = groups.flat_map { |cg| (cg["account_groups"] || []).flat_map { |ag| ag["accounts"] || [] } }
    takenos_json = all_accounts.find { |a| a["id"] == takenos.id }

    assert_not_nil takenos_json
    assert_equal "USD", takenos_json["currency"]
    assert_equal 5821, takenos_json["balance_cents"]
    assert_equal 366_723, takenos_json["converted_balance_cents"]
    assert_in_delta 366_723.0, takenos_json["converted_balance"], 1.0
  end
end
