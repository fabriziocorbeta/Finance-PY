class MerchantAlias < ApplicationRecord
  MATCH_TYPES = %w[exact prefix contains regex].freeze
  REGEX_TIMEOUT_SECONDS = 0.05

  belongs_to :family, optional: true
  belongs_to :merchant
  belongs_to :default_category, class_name: "Category", optional: true
  belongs_to :default_catalog_item, class_name: "MerchantCatalogItem", optional: true

  before_validation :compute_normalized_pattern

  validates :pattern, presence: true
  validates :normalized_pattern, presence: true
  validates :match_type, inclusion: { in: MATCH_TYPES }
  validates :priority, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :normalized_pattern,
            uniqueness: { scope: [ :family_id, :match_type ], case_sensitive: false }

  validate :valid_regex_pattern, if: -> { match_type == "regex" }
  validate :catalog_item_belongs_to_merchant, if: -> { default_catalog_item.present? }

  scope :active, -> { where(active: true) }
  scope :for_family, ->(family_id) {
    family_id.present? ? where(family_id: [ family_id, nil ]) : where(family_id: nil)
  }
  scope :ordered, -> {
    order(Arel.sql("family_id NULLS LAST, priority ASC, LENGTH(normalized_pattern) DESC"))
  }

  after_commit :invalidate_normalization_cache

  def matches?(normalized_description, raw_description: nil)
    return false if normalized_description.blank? && raw_description.blank?

    case match_type
    when "exact"
      normalized_description == normalized_pattern
    when "prefix"
      normalized_description.start_with?(normalized_pattern)
    when "contains"
      normalized_description.include?(normalized_pattern)
    when "regex"
      regex = build_safe_regex
      return false unless regex

      regex.match?(raw_description.to_s) || regex.match?(normalized_description.to_s)
    else
      false
    end
  rescue Regexp::TimeoutError
    Rails.logger.warn("MerchantAlias #{id} regex timed out for pattern=#{pattern.inspect}")
    false
  end

  private

    def compute_normalized_pattern
      return if pattern.blank?

      self.normalized_pattern = if match_type == "regex"
        pattern.to_s.strip
      else
        TransactionNormalizer.normalize_text(pattern)
      end
    end

    def valid_regex_pattern
      Regexp.new(pattern.to_s, Regexp::IGNORECASE)
    rescue RegexpError => e
      errors.add(:pattern, "is not a valid regular expression: #{e.message}")
    end

    def catalog_item_belongs_to_merchant
      if default_catalog_item.merchant_id != merchant_id
        errors.add(:default_catalog_item, "must belong to the same merchant")
      end
    end

    def build_safe_regex
      Regexp.new(pattern.to_s, Regexp::IGNORECASE, timeout: REGEX_TIMEOUT_SECONDS)
    rescue ArgumentError
      Regexp.new(pattern.to_s, Regexp::IGNORECASE)
    rescue RegexpError
      nil
    end

    def invalidate_normalization_cache
      TransactionNormalizer.clear_cache(family_id)
    end
end
