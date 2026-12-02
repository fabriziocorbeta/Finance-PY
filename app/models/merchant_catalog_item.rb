class MerchantCatalogItem < ApplicationRecord
  belongs_to :family, optional: true
  belongs_to :merchant

  has_many :merchant_aliases, foreign_key: :default_catalog_item_id, dependent: :nullify

  validates :commercial_item_name, presence: true
  validates :unit_of_measure, presence: true
  validates :currency, presence: true
  validates :reference_unit_price, numericality: { greater_than: 0 }, allow_nil: true
  validates :price_tolerance_pct, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 100 }

  scope :active, -> { where(active: true) }
  scope :for_family, ->(family_id) {
    family_id.present? ? where(family_id: [ family_id, nil ]) : where(family_id: nil)
  }

  after_commit :invalidate_normalization_cache

  # Infers estimated quantity from a transaction total amount using the
  # catalog item's reference_unit_price. Returns nil when price/amount are
  # unavailable or currencies do not match.
  def infer_quantity(total_amount, currency: nil)
    return nil unless active?
    return nil if reference_unit_price.blank? || reference_unit_price <= 0
    return nil if total_amount.blank?
    return nil if currency.present? && self.currency.present? && currency.to_s.upcase != self.currency.to_s.upcase

    abs_amount = BigDecimal(total_amount.to_s).abs
    return nil if abs_amount <= 0

    unit_price = reference_unit_price.to_d
    quantity = (abs_amount / unit_price).round(4)

    {
      "catalog_item_id" => id,
      "item_name" => commercial_item_name,
      "unit_price" => unit_price.to_s("F"),
      "inferred_quantity" => quantity.to_s("F"),
      "unit_of_measure" => unit_of_measure,
      "estimated" => true
    }
  rescue ArgumentError, TypeError
    nil
  end

  private

    def invalidate_normalization_cache
      TransactionNormalizer.clear_cache(family_id)
    end
end
