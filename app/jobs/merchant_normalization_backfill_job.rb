class MerchantNormalizationBackfillJob < ApplicationJob
  queue_as :medium_priority

  def perform(family)
    TransactionNormalizer.new(family: family).backfill_unmatched!(limit: 1000)
  ensure
    Rails.cache.delete("merchant_normalization_backfill:#{family.id}")
  end
end
