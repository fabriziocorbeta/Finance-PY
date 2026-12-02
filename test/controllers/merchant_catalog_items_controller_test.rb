require "test_helper"

class MerchantCatalogItemsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @family = @user.family
    @merchant = merchants(:netflix)
  end

  test "creates, updates and destroys catalog item" do
    assert_difference("MerchantCatalogItem.count", 1) do
      post merchant_catalog_items_path, params: {
        merchant_catalog_item: {
          merchant_id: @merchant.id,
          commercial_item_name: "Alcohol Energy",
          unit_of_measure: "liter",
          reference_unit_price: 6850,
          price_tolerance_pct: 5.0,
          currency: "PYG",
          active: true
        }
      }
    end
    assert_redirected_to merchant_normalizations_path

    item = MerchantCatalogItem.order(:created_at).last
    patch merchant_catalog_item_path(item), params: {
      merchant_catalog_item: { reference_unit_price: 7000 }
    }
    assert_redirected_to merchant_normalizations_path
    assert_equal 7000.to_d, item.reload.reference_unit_price

    assert_difference("MerchantCatalogItem.count", -1) do
      delete merchant_catalog_item_path(item)
    end
    assert_redirected_to merchant_normalizations_path
  end
end
