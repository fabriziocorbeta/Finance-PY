module ExchangeRate::Provided
  extend ActiveSupport::Concern

  class_methods do
    def provider
      provider = ENV["EXCHANGE_RATE_PROVIDER"].presence || Setting.exchange_rate_provider
      registry = Provider::Registry.for_concept(:exchange_rates)
      registry.get_provider(provider.to_sym)
    end

    # Maximum number of days to look back for a cached rate before calling the provider.
    NEAREST_RATE_LOOKBACK_DAYS = 5

    def find_or_fetch_rate(from:, to:, date: Date.current, cache: true)
      return ExchangeRate.new(from_currency: from, to_currency: to, date: date, rate: BigDecimal("1")) if from == to

      rate = find_by(from_currency: from, to_currency: to, date: date)
      return rate if rate.present?

      # Reuse the nearest recently-cached rate before hitting the provider.
      # Providers like Yahoo Finance return the most recent trading-day rate
      # (e.g. Friday for a Saturday request) and save it under that date, so
      # subsequent requests for the weekend date always miss the exact lookup
      # and trigger redundant API calls.
      nearest = find_cached_rate_within_lookback(from: from, to: to, date: date)
      return nearest if nearest.present?

      fetched = fetch_from_providers(from: from, to: to, date: date, cache: cache)
      return fetched if fetched.present?

      # Last-resort DB fallback when live providers are unavailable or rate-limited:
      # reuse the most recent stored rate (direct or inverse) instead of falling
      # back to a 1:1 rate and misreporting foreign currency totals.
      find_latest_stored_rate(from: from, to: to, date: date)
    end

    # Batch-fetches exchange rates for multiple source currencies.
    # Returns a hash mapping each currency to its numeric rate, defaulting to 1 when unavailable.
    def rates_for(currencies, to:, date: Date.current)
      currencies.uniq.each_with_object({}) do |currency, map|
        if currency == to
          map[currency] = 1
          next
        end

        rate = find_or_fetch_rate(from: currency, to: to, date: date)
        if rate.nil?
          Rails.logger.warn("No exchange rate found for #{currency}/#{to} on #{date}, using 1")
        elsif rate.date != date
          Rails.logger.debug("FX rate #{currency}/#{to}: using #{rate.date} for #{date} (gap=#{(date - rate.date).to_i}d)")
        end
        map[currency] = rate&.rate || 1
      end
    end

    def fallback_providers_for(primary)
      return [] if Rails.env.test?

      Provider::Registry.for_concept(:exchange_rates).providers.reject { |p| p.class == primary&.class }
    end

    # @return [Integer] The number of exchange rates synced
    def import_provider_rates(from:, to:, start_date:, end_date:, clear_cache: false)
      active_provider = provider || fallback_providers_for(nil).first
      unless active_provider.present?
        Rails.logger.warn("No provider configured for ExchangeRate.import_provider_rates")
        return 0
      end

      # Prevent concurrent syncs from fetching the same currency pair for overlapping
      # date ranges. The lock is scoped to (pair + start_date) so that a broader range
      # (e.g. daily job needing older history) is not blocked by a narrower account sync.
      #
      # Uses an owner-token pattern: the lock value is a unique token so the ensure
      # block only deletes its own lock, not one acquired by a different worker after
      # expiry. TTL is 5 minutes to cover worst-case throttle + rate-limit retry waits
      # (~3 minutes with TwelveData).
      lock_key = "exchange_rate_import:#{from}:#{to}:#{start_date}"
      lock_token = SecureRandom.uuid
      acquired = Rails.cache.write(lock_key, lock_token, expires_in: 5.minutes, unless_exist: true)

      unless acquired
        Rails.logger.info("Skipping exchange rate import for #{from}/#{to} from #{start_date} — already in progress")
        return 0
      end

      begin
        ExchangeRate::Importer.new(
          exchange_rate_provider: active_provider,
          from: from,
          to: to,
          start_date: start_date,
          end_date: end_date,
          clear_cache: clear_cache
        ).import_provider_rates
      ensure
        # Only delete the lock if we still own it (it hasn't expired and been
        # re-acquired by another worker).
        Rails.cache.delete(lock_key) if Rails.cache.read(lock_key) == lock_token
      end
    end

    private
      def find_cached_rate_within_lookback(from:, to:, date:)
        lookback_range = (date - NEAREST_RATE_LOOKBACK_DAYS)..date

        direct = where(from_currency: from, to_currency: to)
                   .where(date: lookback_range)
                   .where("rate > 0")
                   .order(date: :desc)
                   .first
        return direct if direct.present?

        inverse = where(from_currency: to, to_currency: from)
                    .where(date: lookback_range)
                    .where("rate > 0")
                    .order(date: :desc)
                    .first
        invert_exchange_rate(inverse, from: from, to: to)
      end

      def find_latest_stored_rate(from:, to:, date:)
        direct = where(from_currency: from, to_currency: to).where("date <= ? AND rate > 0", date).order(date: :desc).first ||
                 where(from_currency: from, to_currency: to).where("date > ? AND rate > 0", date).order(date: :asc).first
        return direct if direct.present?

        inverse = where(from_currency: to, to_currency: from).where("date <= ? AND rate > 0", date).order(date: :desc).first ||
                  where(from_currency: to, to_currency: from).where("date > ? AND rate > 0", date).order(date: :asc).first
        invert_exchange_rate(inverse, from: from, to: to)
      end

      def invert_exchange_rate(inverse, from:, to:)
        return nil unless inverse&.rate&.positive?

        ExchangeRate.new(
          from_currency: from,
          to_currency: to,
          date: inverse.date,
          rate: (BigDecimal("1") / inverse.rate.to_d).round(12)
        )
      end

      def fetch_from_providers(from:, to:, date:, cache:)
        primary = provider
        candidates = [ primary, *fallback_providers_for(primary) ].compact

        candidates.each do |candidate|
          response = candidate.fetch_exchange_rate(from: from, to: to, date: date)
          next unless response&.success? && response.data&.rate.to_f.positive?

          rate = response.data
          persist_fetched_rate(rate) if cache
          return rate
        rescue StandardError => e
          Rails.logger.warn("Exchange rate provider #{candidate.class.name} failed for #{from}/#{to}: #{e.message}")
        end

        nil
      end

      def persist_fetched_rate(rate)
        ExchangeRate.find_or_create_by!(
          from_currency: rate.from,
          to_currency: rate.to,
          date: rate.date
        ) do |exchange_rate|
          exchange_rate.rate = rate.rate
        end
      rescue ActiveRecord::RecordNotUnique
        ExchangeRate.find_by!(
          from_currency: rate.from,
          to_currency: rate.to,
          date: rate.date
        )
      end
  end
end
