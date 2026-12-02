class MerchantNormalizationsController < ApplicationController
  UnmatchedGroup = Struct.new(
    :normalized_description,
    :raw_description,
    :occurrences_count,
    :total_amount,
    :currency,
    :last_seen_date,
    keyword_init: true
  )

  def index
    @breadcrumbs = [
      [ t("breadcrumbs.home"), root_path ],
      [ t("breadcrumbs.merchants"), family_merchants_path ],
      [ t(".title"), nil ]
    ]

    @unmatched_total_count = Current.family.transactions.unmatched_normalization.count
    @matched_total_count = Current.family.transactions.normalized_deterministically.count
    @unmatched_groups = build_unmatched_groups

    @aliases = MerchantAlias
      .for_family(Current.family.id)
      .includes(:merchant, :default_category, :default_catalog_item)
      .ordered

    @catalog_items = MerchantCatalogItem
      .for_family(Current.family.id)
      .includes(:merchant)
      .order(:commercial_item_name)

    render layout: "settings"
  end

  def backfill
    unmatched_count = Current.family.transactions.unmatched_normalization.count

    if unmatched_count.zero?
      return redirect_to merchant_normalizations_path, notice: t(".nothing_pending")
    end

    if unmatched_count <= 250
      updated = TransactionNormalizer.new(family: Current.family).backfill_unmatched!(limit: 250)
      redirect_to merchant_normalizations_path, notice: t(".success", count: updated)
    else
      cache_key = "merchant_normalization_backfill:#{Current.family.id}"
      unless Rails.cache.write(cache_key, true, expires_in: 10.minutes, unless_exist: true)
        return redirect_to merchant_normalizations_path, alert: t(".already_running")
      end

      MerchantNormalizationBackfillJob.perform_later(Current.family)
      redirect_to merchant_normalizations_path, notice: t(".enqueued")
    end
  end

  private

    def build_unmatched_groups
      recent_unmatched = Current.family.transactions
        .unmatched_normalization
        .joins(:entry)
        .includes(:entry)
        .order("entries.date DESC")
        .limit(200)

      grouped = {}
      recent_unmatched.each do |tx|
        meta = tx.normalization_metadata
        raw_desc = meta["raw_description"].presence || tx.entry&.name.to_s
        norm_key = meta["normalized_description"].presence || TransactionNormalizer.normalize_text(raw_desc)
        next if norm_key.blank?

        entry = tx.entry
        group = grouped[norm_key] ||= UnmatchedGroup.new(
          normalized_description: norm_key,
          raw_description: raw_desc,
          occurrences_count: 0,
          total_amount: 0.to_d,
          currency: entry&.currency || Current.family.primary_currency_code,
          last_seen_date: entry&.date
        )

        group.occurrences_count += 1
        group.total_amount += entry.amount.to_d.abs if entry&.amount.present?
        if entry&.date.present? && (group.last_seen_date.nil? || entry.date > group.last_seen_date)
          group.last_seen_date = entry.date
        end
      end

      grouped.values.sort_by { |g| [ -g.occurrences_count, -(g.last_seen_date&.jd || 0) ] }
    end
end
