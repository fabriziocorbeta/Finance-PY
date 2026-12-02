require "test_helper"

class MerchantNormalizationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @family = @user.family
    @account = accounts(:depository)
  end

  test "index shows manual review queue, aliases, and catalog items" do
    tx = Transaction.create!(
      family: @family,
      extra: {
        "normalization" => {
          "status" => "unmatched",
          "needs_review" => true,
          "raw_description" => "COMPRA POS EST 4TO BARRIO",
          "normalized_description" => "compra pos est 4to barrio"
        }
      }
    )
    Entry.create!(
      account: @account,
      date: Date.current,
      name: "COMPRA POS EST 4TO BARRIO",
      amount: -150_000,
      currency: "PYG",
      entryable: tx
    )

    get merchant_normalizations_path
    assert_response :success
    assert_includes response.body, "COMPRA POS EST 4TO BARRIO"
  end

  test "backfill normalizes pending transactions when matching alias exists" do
    merchant = @family.merchants.create!(
      name: "Energy 4to Barrio",
      legal_name: "Grupo Crisma S.A.",
      commercial_name: "Energy - Estación Cuarto Barrio"
    )
    tx = Transaction.create!(
      family: @family,
      extra: {
        "normalization" => {
          "status" => "unmatched",
          "needs_review" => true,
          "raw_description" => "COMPRA POS EST. 4TO BARRIO",
          "normalized_description" => "compra pos est 4to barrio"
        }
      }
    )
    Entry.create!(
      account: @account,
      date: Date.current,
      name: "COMPRA POS EST. 4TO BARRIO",
      amount: -150_000,
      currency: "PYG",
      entryable: tx
    )

    MerchantAlias.create!(
      family: @family,
      merchant: merchant,
      pattern: "EST 4TO BARRIO",
      match_type: "contains"
    )

    post backfill_merchant_normalizations_path
    assert_redirected_to merchant_normalizations_path

    tx.reload
    assert_equal merchant.id, tx.merchant_id
    assert_equal "matched", tx.normalization_metadata["status"]
  end
end
