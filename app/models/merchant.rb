class Merchant < ApplicationRecord
  TYPES = %w[FamilyMerchant ProviderMerchant].freeze

  has_many :transactions, dependent: :nullify
  has_many :recurring_transactions, dependent: :destroy
  has_many :merchant_aliases, dependent: :destroy
  has_many :merchant_catalog_items, dependent: :destroy

  validates :name, presence: true
  validates :type, inclusion: { in: TYPES }

  scope :alphabetically, -> { order(:name) }
  scope :available_for_family, ->(family) {
    where(type: "ProviderMerchant").or(where(family_id: family.id))
  }

  def display_commercial_name
    commercial_name.presence || name
  end
end
