require "test_helper"

class MerchantAliasesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @family = @user.family
    @merchant = merchants(:netflix)
    @category = @family.categories.create!(name: "Combustibles")
  end

  test "new pre-fills pattern" do
    get new_merchant_alias_path(pattern: "EST 4TO BARRIO")
    assert_response :success
    assert_includes response.body, "EST 4TO BARRIO"
  end

  test "creates alias and optionally backfills unmatched transactions" do
    account = accounts(:depository)
    tx = Transaction.create!(
      family: @family,
      extra: {
        "normalization" => {
          "status" => "unmatched",
          "needs_review" => true,
          "raw_description" => "COMPRA EST 4TO BARRIO",
          "normalized_description" => "compra est 4to barrio"
        }
      }
    )
    Entry.create!(
      account: account,
      date: Date.current,
      name: "COMPRA EST 4TO BARRIO",
      amount: -100_000,
      currency: "PYG",
      entryable: tx
    )

    assert_difference("MerchantAlias.count", 1) do
      post merchant_aliases_path, params: {
        apply_backfill: "1",
        merchant_alias: {
          merchant_id: @merchant.id,
          default_category_id: @category.id,
          pattern: "EST 4TO BARRIO",
          match_type: "contains",
          priority: 10,
          active: true
        }
      }
    end

    assert_redirected_to merchant_normalizations_path
    tx.reload
    assert_equal @merchant.id, tx.merchant_id
    assert_equal @category.id, tx.category_id
  end

  test "updates and destroys family alias" do
    alias_record = MerchantAlias.create!(
      family: @family,
      merchant: @merchant,
      pattern: "OLD PATTERN",
      match_type: "contains"
    )

    patch merchant_alias_path(alias_record), params: {
      merchant_alias: { pattern: "NEW PATTERN", match_type: "prefix" }
    }
    assert_redirected_to merchant_normalizations_path
    assert_equal "new pattern", alias_record.reload.normalized_pattern

    assert_difference("MerchantAlias.count", -1) do
      delete merchant_alias_path(alias_record)
    end
    assert_redirected_to merchant_normalizations_path
  end

  test "cannot modify global alias" do
    global_merchant = ProviderMerchant.create!(name: "Global", source: "ai")
    global_alias = MerchantAlias.create!(
      family: nil,
      merchant: global_merchant,
      pattern: "GLOBAL",
      match_type: "contains"
    )

    patch merchant_alias_path(global_alias), params: {
      merchant_alias: { pattern: "HIJACKED" }
    }
    assert_response :not_found
  end
end
