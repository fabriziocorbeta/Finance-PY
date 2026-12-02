class MerchantAliasesController < ApplicationController
  before_action :set_alias, only: %i[edit update destroy]
  before_action :load_form_collections, only: %i[new create edit update]

  def new
    @merchant_alias = Current.family.merchant_aliases.build(
      pattern: params[:pattern].to_s,
      match_type: params[:match_type].presence || "contains",
      merchant_id: params[:merchant_id].presence,
      priority: 50,
      active: true
    )
    @apply_backfill = params[:pattern].present?
  end

  def create
    @merchant_alias = Current.family.merchant_aliases.build(sanitized_alias_params)
    @apply_backfill = params[:apply_backfill] == "1"

    if @merchant_alias.save
      updated_count = if @apply_backfill
        TransactionNormalizer.new(family: Current.family).backfill_unmatched!(limit: 250)
      else
        0
      end

      notice = if updated_count > 0
        t(".success_with_backfill", count: updated_count)
      else
        t(".success")
      end

      respond_to do |format|
        format.html { redirect_to merchant_normalizations_path, notice: notice }
        format.turbo_stream { render turbo_stream: turbo_stream.action(:redirect, merchant_normalizations_path) }
      end
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    @apply_backfill = false
  end

  def update
    @apply_backfill = params[:apply_backfill] == "1"

    if @merchant_alias.update(sanitized_alias_params)
      if @apply_backfill
        TransactionNormalizer.new(family: Current.family).backfill_unmatched!(limit: 250)
      end

      respond_to do |format|
        format.html { redirect_to merchant_normalizations_path, notice: t(".success") }
        format.turbo_stream { render turbo_stream: turbo_stream.action(:redirect, merchant_normalizations_path) }
      end
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @merchant_alias.destroy!
    redirect_to merchant_normalizations_path, notice: t(".success")
  end

  private

    def set_alias
      @merchant_alias = Current.family.merchant_aliases.find(params[:id])
    end

    def load_form_collections
      @merchants = allowed_merchants.order(Arel.sql("LOWER(COALESCE(name, ''))"))
      @categories = Current.family.categories.alphabetically
      @catalog_items = MerchantCatalogItem
        .for_family(Current.family.id)
        .active
        .includes(:merchant)
        .order(:commercial_item_name)
    end

    def allowed_merchants
      Merchant.available_for_family(Current.family)
    end

    def alias_params
      params.require(:merchant_alias).permit(
        :merchant_id,
        :default_category_id,
        :default_catalog_item_id,
        :pattern,
        :match_type,
        :priority,
        :active
      )
    end

    def sanitized_alias_params
      attrs = alias_params.to_h

      if attrs["merchant_id"].present?
        attrs["merchant_id"] = allowed_merchants.where(id: attrs["merchant_id"]).pick(:id)
      end

      if attrs["default_category_id"].present?
        attrs["default_category_id"] = Current.family.categories.where(id: attrs["default_category_id"]).pick(:id)
      end

      if attrs["default_catalog_item_id"].present?
        attrs["default_catalog_item_id"] = MerchantCatalogItem
          .for_family(Current.family.id)
          .where(id: attrs["default_catalog_item_id"])
          .pick(:id)
      end

      attrs
    end
end
