# frozen_string_literal: true

require "test_helper"

class Settings::IosShortcutsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    @user.api_keys.destroy_all
    sign_in @user

    @card_account = accounts(:credit_card)
  end

  test "renders show page" do
    get settings_ios_shortcut_path
    assert_response :success
  end

  test "creates and revokes ios_shortcut API key" do
    assert_difference "ApiKey.count", 1 do
      post settings_ios_shortcut_path
    end

    assert_redirected_to settings_ios_shortcut_path
    assert flash[:plain_ios_key].present?
    assert_equal true, flash[:newly_created_ios_key]

    key = @user.api_keys.active.ios_shortcut.first
    assert_not_nil key
    assert_equal [ "ios_shortcut" ], key.scopes

    delete settings_ios_shortcut_path
    assert_redirected_to settings_ios_shortcut_path
    assert key.reload.revoked?
  end

  test "updates wallet card mappings and default account" do
    patch update_mappings_settings_ios_shortcut_path, params: {
      mappings: {
        @card_account.id => {
          wallet_card_name: "Itau Visa Wallet",
          card_identifier: "9012"
        }
      },
      default_account_id: @card_account.id
    }

    assert_redirected_to settings_ios_shortcut_path
    @card_account.reload
    assert_equal "9012", @card_account.card_identifier
    assert_equal "Itau Visa Wallet", @card_account.credit_card.wallet_card_name
    assert_equal @card_account.id, @user.reload.default_account_id
  end

  test "simulates Apple Pay purchase in preview mode without creating Entry" do
    @card_account.update!(currency: "PYG", card_identifier: "4421")
    @card_account.credit_card.update!(wallet_card_name: "Itau Visa")
    @user.family.categories.create!(name: "Supermercado", color: "#10b981", lucide_icon: "shopping-bag")

    assert_no_difference "Entry.count" do
      post simulate_settings_ios_shortcut_path,
           params: {
             simulation: {
               merchant: "Superseis",
               amount: "85000",
               currency: "PYG",
               card_name: "Itau Visa"
             }
           },
           as: :json
    end

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal true, body["ok"]
    assert_equal false, body["persisted"]
    assert_equal @card_account.name, body["account_name"]
    assert_equal "Supermercado", body["category_name"]
    assert_equal "L4_keywords", body["categorization_level"]
  end
end
