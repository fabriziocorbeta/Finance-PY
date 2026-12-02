class MerchantCatalogItemsController < ApplicationController
  before_action :set_catalog_item, only: %i[edit update destroy]
  before_action :load_merchants, only: %i[new create edit update]

  def new
    @catalog_item = Current.family.merchant_catalog_items.build(
      merchant_id: params[:merchant_id].presence,
      unit_of_measure: "liter",
      currency: Current.family.primary_currency_code,
      price_tolerance_pct: 5.0,
      active: true
    )
  end

  def create
    @catalog_item = Current.family.merchant_catalog_items.build(sanitized_catalog_item_params)

    if @catalog_item.save
      respond_to do |format|
        format.html { redirect_to merchant_normalizations_path, notice: t(".success") }
        format.turbo_stream { render turbo_stream: turbo_stream.action(:redirect, merchant_normalizations_path) }
      end
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @catalog_item.update(sanitized_catalog_item_params)
      respond_to do |format|
        format.html { redirect_to merchant_normalizations_path, notice: t(".success") }
        format.turbo_stream { render turbo_stream: turbo_stream.action(:redirect, merchant_normalizations_path) }
      end
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @catalog_item.destroy!
    redirect_to merchant_normalizations_path, notice: t(".success")
  end

  private

    def set_catalog_item
      @catalog_item = Current.family.merchant_catalog_items.find(params[:id])
    end

    def load_merchants
      @merchants = allowed_merchants.order(Arel.sql("LOWER(COALESCE(name, ''))"))
    end

    def allowed_merchants
      Merchant.available_for_family(Current.family)
    end

    def catalog_item_params
      params.require(:merchant_catalog_item).permit(
        :merchant_id,
        :commercial_item_name,
        :unit_of_measure,
        :reference_unit_price,
        :price_tolerance_pct,
        :currency,
        :effective_from,
        :active
      )
    end

    def sanitized_catalog_item_params
      attrs = catalog_item_params.to_h

      if attrs["merchant_id"].present?
        attrs["merchant_id"] = allowed_merchants.where(id: attrs["merchant_id"]).pick(:id)
      end

      attrs
    end
end
