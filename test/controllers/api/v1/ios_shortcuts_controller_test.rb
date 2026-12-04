# frozen_string_literal: true

require "test_helper"

class Api::V1::IosShortcutsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    @family = @user.family
    @family.update!(currency: "PYG")
    @user.api_keys.destroy_all

    @ios_key = ApiKey.create!(
      user: @user,
      name: "Apple Pay Shortcut",
      key: ApiKey.generate_secure_key,
      scopes: [ "ios_shortcut" ],
      source: "ios_shortcut"
    )
    @read_key = ApiKey.create!(
      user: @user,
      name: "Read Only Key",
      key: ApiKey.generate_secure_key,
      scopes: [ "read" ],
      source: "web"
    )
    @write_key = ApiKey.create!(
      user: @user,
      name: "Read Write Key",
      key: ApiKey.generate_secure_key,
      scopes: [ "read_write" ],
      source: "mobile"
    )

    [ @ios_key, @read_key, @write_key ].each do |k|
      Redis.new.del("api_rate_limit:#{k.id}")
    end

    @card_account = @family.accounts.create!(
      owner: @user,
      name: "Itaú Visa Infinite",
      balance: 500_000,
      currency: "PYG",
      card_identifier: "4421",
      accountable: CreditCard.new(
        issuer_code: "itau_py",
        card_network: "visa",
        wallet_card_name: "Itau Visa",
        credit_limit: 5_000_000
      )
    )
    @family.categories.create!(name: "Supermercado", color: "#10b981", lucide_icon: "shopping-bag")
  end

  test "security: ios_shortcut token is blocked from /api/v1/accounts with 403 insufficient_scope" do
    get "/api/v1/accounts", headers: { "X-Api-Key" => @ios_key.plain_key }

    assert_response :forbidden
    body = JSON.parse(response.body)
    assert_equal "insufficient_scope", body["error"]
  end

  test "security: read-only web token is blocked from ios_shortcuts endpoints with 403" do
    get "/api/v1/ios_shortcuts/metadata", headers: { "X-Api-Key" => @read_key.plain_key }
    assert_response :forbidden

    post "/api/v1/ios_shortcuts/expenses",
         params: { wallet_card_name: "Itau Visa", amount: "35000", merchant: "Biggie" },
         headers: { "X-Api-Key" => @read_key.plain_key }
    assert_response :forbidden
  end

  test "returns metadata with categories and accounts for ios_shortcut key" do
    get "/api/v1/ios_shortcuts/metadata", headers: { "X-Api-Key" => @ios_key.plain_key }

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal @family.id, body["family"]["id"]
    assert_equal "PYG", body["family"]["currency"]
    assert body["categories"].any? { |c| c["name"] == "Supermercado" }

    card_meta = body["accounts"].find { |a| a["id"] == @card_account.id }
    assert_not_nil card_meta
    assert_equal "Itau Visa", card_meta["wallet_card_name"]
    assert_equal "4421", card_meta["card_identifier"]
  end

  test "creates Apple Pay expense and returns 200 on idempotent retry" do
    payload = {
      wallet_card_name: "Itau Visa",
      amount: "Gs. 35.000",
      merchant: "Biggie Express",
      timestamp: "2026-12-03T15:00:00Z",
      device: "iPhone 16 Pro"
    }

    assert_difference -> { Entry.count } => 1, -> { Transaction.count } => 1 do
      post "/api/v1/ios_shortcuts/expenses",
           params: payload,
           headers: { "X-Api-Key" => @ios_key.plain_key },
           as: :json
    end

    assert_response :created
    body = JSON.parse(response.body)
    assert_equal true, body["received"]
    assert_equal false, body["duplicate"]
    assert_equal "Biggie Express", body["merchant"]
    assert_equal "L4_keywords", body["categorization_level"]
    assert_includes body["notification_summary"], "Registrado: Biggie Express"

    # Idempotent retry
    assert_no_difference "Entry.count" do
      post "/api/v1/ios_shortcuts/expenses",
           params: payload,
           headers: { "X-Api-Key" => @ios_key.plain_key },
           as: :json
    end

    assert_response :ok
    retry_body = JSON.parse(response.body)
    assert_equal true, retry_body["duplicate"]
    assert_includes retry_body["notification_summary"], "Ya registrado"
  end

  test "returns 422 when payload fails validation or account resolution" do
    post "/api/v1/ios_shortcuts/expenses",
         params: { wallet_card_name: "Nonexistent Card", amount: "invalid" },
         headers: { "X-Api-Key" => @ios_key.plain_key },
         as: :json

    assert_response :unprocessable_entity
    body = JSON.parse(response.body)
    assert_equal "unprocessable_entity", body["error"]
  end
end
