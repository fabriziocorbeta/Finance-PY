require "test_helper"

class TransactionNormalizerTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @category = @family.categories.create!(name: "Combustibles")
    @merchant = @family.merchants.create!(
      name: "Energy 4to Barrio",
      legal_name: "Grupo Crisma S.A.",
      commercial_name: "Energy - Estación Cuarto Barrio",
      tax_id: "80012345-6",
      metadata: { "zone" => "Cuarto Barrio", "vertical" => "fuel" }
    )
    @catalog_item = MerchantCatalogItem.create!(
      family: @family,
      merchant: @merchant,
      commercial_item_name: "Alcohol Energy",
      unit_of_measure: "liter",
      reference_unit_price: 6850,
      price_tolerance_pct: 5.0,
      currency: "PYG"
    )
    @alias = MerchantAlias.create!(
      family: @family,
      merchant: @merchant,
      default_category: @category,
      default_catalog_item: @catalog_item,
      pattern: "EST 4TO BARRIO",
      match_type: "contains",
      priority: 10
    )
    TransactionNormalizer.clear_cache(@family.id)
    TransactionNormalizer.clear_cache(nil)
  end

  test "resolves matching alias with legal, commercial, tax_id and catalog inference" do
    normalizer = TransactionNormalizer.new(family: @family)
    result = normalizer.resolve(
      description: "COMPRA POS EST. 4TO BARRIO ENERGY",
      amount: -150_000,
      currency: "PYG"
    )

    assert result.matched?
    assert_equal @merchant.id, result.merchant_id
    assert_equal @category.id, result.category_id

    payload = result.normalization_payload
    assert_equal "matched", payload["status"]
    assert_equal false, payload["needs_review"]
    assert_equal @alias.id, payload["alias_id"]
    assert_equal "contains", payload["match_type"]
    assert_equal "Grupo Crisma S.A.", payload["legal_name"]
    assert_equal "Energy - Estación Cuarto Barrio", payload["commercial_name"]
    assert_equal "80012345-6", payload["tax_id"]
    assert_equal "Alcohol Energy", payload["item_name"]
    assert_equal "6850.0", payload["unit_price"]
    assert_equal "21.8978", payload["inferred_quantity"]
    assert_equal "liter", payload["unit_of_measure"]
    assert_equal "deterministic_alias", payload["pipeline_stage"]
  end

  test "routes unmatched description to manual review queue payload" do
    normalizer = TransactionNormalizer.new(family: @family)
    result = normalizer.resolve(
      description: "COMPRA POS COMERCIO DESCONOCIDO 999",
      amount: -50_000,
      currency: "PYG"
    )

    assert_not result.matched?
    assert_nil result.merchant_id
    assert_equal "unmatched", result.normalization_payload["status"]
    assert_equal true, result.normalization_payload["needs_review"]
    assert_equal "manual_review_queue", result.normalization_payload["pipeline_stage"]
  end

  test "family alias takes precedence over global alias" do
    global_merchant = ProviderMerchant.create!(
      name: "Global Energy",
      source: "ai",
      legal_name: "Global S.A."
    )
    MerchantAlias.create!(
      family: nil,
      merchant: global_merchant,
      pattern: "EST 4TO BARRIO",
      match_type: "contains",
      priority: 1
    )

    normalizer = TransactionNormalizer.new(family: @family)
    result = normalizer.resolve(description: "EST. 4TO BARRIO")

    assert result.matched?
    assert_equal @merchant.id, result.merchant_id
  end

  test "apply_to_transaction respects locked attributes and existing category" do
    other_category = @family.categories.create!(name: "Otros")
    transaction = Transaction.new(
      family: @family,
      category_id: other_category.id,
      locked_attributes: { "merchant_id" => Time.current.iso8601 }
    )

    normalizer = TransactionNormalizer.new(family: @family)
    normalizer.apply_to_transaction(
      transaction,
      description: "COMPRA POS EST. 4TO BARRIO ENERGY",
      amount: -150_000,
      currency: "PYG",
      persist: false
    )

    assert_nil transaction.merchant_id
    assert_equal other_category.id, transaction.category_id
    assert_equal "matched", transaction.normalization_metadata["status"]
  end
end
