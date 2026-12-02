require "test_helper"

class MerchantAliasTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @merchant = @family.merchants.create!(
      name: "Energy 4to Barrio",
      legal_name: "Grupo Crisma S.A.",
      commercial_name: "Energy - Estación Cuarto Barrio",
      tax_id: "80012345-6"
    )
  end

  test "normalizes pattern before validation" do
    alias_record = MerchantAlias.create!(
      family: @family,
      merchant: @merchant,
      pattern: "  EST. 4to Bárrio  ",
      match_type: "contains"
    )

    assert_equal "est 4to barrio", alias_record.normalized_pattern
  end

  test "rejects invalid regex pattern" do
    alias_record = MerchantAlias.new(
      family: @family,
      merchant: @merchant,
      pattern: "[unclosed",
      match_type: "regex"
    )

    assert_not alias_record.valid?
    assert alias_record.errors[:pattern].any?
  end

  test "validates catalog item belongs to same merchant" do
    other_merchant = @family.merchants.create!(name: "Otro Comercio")
    catalog_item = MerchantCatalogItem.create!(
      family: @family,
      merchant: other_merchant,
      commercial_item_name: "Producto X",
      unit_of_measure: "unit",
      reference_unit_price: 10_000
    )

    alias_record = MerchantAlias.new(
      family: @family,
      merchant: @merchant,
      default_catalog_item: catalog_item,
      pattern: "EST 4TO BARRIO",
      match_type: "contains"
    )

    assert_not alias_record.valid?
    assert alias_record.errors[:default_catalog_item].any?
  end

  test "supports exact, prefix, contains and regex matching" do
    exact = MerchantAlias.create!(family: @family, merchant: @merchant, pattern: "EST 4TO BARRIO", match_type: "exact")
    prefix = MerchantAlias.create!(family: @family, merchant: @merchant, pattern: "COMPRA POS", match_type: "prefix")
    contains = MerchantAlias.create!(family: @family, merchant: @merchant, pattern: "4TO BARRIO", match_type: "contains")
    regex = MerchantAlias.create!(family: @family, merchant: @merchant, pattern: 'est\.?\s+4to\s+barrio', match_type: "regex")

    normalized = TransactionNormalizer.normalize_text("COMPRA POS EST. 4TO BARRIO ENERGY")

    assert_not exact.matches?(normalized)
    assert exact.matches?("est 4to barrio")
    assert prefix.matches?(normalized)
    assert contains.matches?(normalized)
    assert regex.matches?(normalized, raw_description: "COMPRA POS EST. 4TO BARRIO ENERGY")
  end
end
