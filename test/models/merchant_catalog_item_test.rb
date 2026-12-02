require "test_helper"

class MerchantCatalogItemTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @merchant = @family.merchants.create!(
      name: "Energy 4to Barrio",
      legal_name: "Grupo Crisma S.A.",
      commercial_name: "Energy - Estación Cuarto Barrio"
    )
  end

  test "infers estimated quantity from total amount and reference unit price" do
    item = MerchantCatalogItem.create!(
      family: @family,
      merchant: @merchant,
      commercial_item_name: "Alcohol Energy",
      unit_of_measure: "liter",
      reference_unit_price: 6850,
      currency: "PYG"
    )

    inferred = item.infer_quantity(-150_000, currency: "PYG")

    assert_equal item.id, inferred["catalog_item_id"]
    assert_equal "Alcohol Energy", inferred["item_name"]
    assert_equal "6850.0", inferred["unit_price"]
    assert_equal "21.8978", inferred["inferred_quantity"]
    assert_equal "liter", inferred["unit_of_measure"]
    assert_equal true, inferred["estimated"]
  end

  test "returns nil when currency does not match or item is inactive" do
    item = MerchantCatalogItem.create!(
      family: @family,
      merchant: @merchant,
      commercial_item_name: "Alcohol Energy",
      unit_of_measure: "liter",
      reference_unit_price: 6850,
      currency: "PYG"
    )

    assert_nil item.infer_quantity(150_000, currency: "USD")

    item.update!(active: false)
    assert_nil item.infer_quantity(150_000, currency: "PYG")
  end
end
