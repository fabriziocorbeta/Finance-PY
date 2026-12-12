class AndroidPurchase::WebhookProcessor
  Error = Class.new(StandardError)

  # Best-effort merchant match for fuel-station purchases captured from a
  # bank notification (see ContinentalSmsExtractor on the Android side).
  # Not exhaustive -- only brands confirmed against real captured
  # notifications so far; extend as more are seen in the wild.
  # PETROPAR added 2026-10-18 after a real capture ("PETROPAR CONMEBOL",
  # Gs. 72.000) came through uncategorized -- it is the state fuel company,
  # so it is at least as common here as the private brands already listed.
  FUEL_MERCHANT_KEYWORDS = %w[PETROBRAS COPETROL PUMA ENERGY BARCOS PETROPAR].freeze

  # Concept-based categorization for INCOME captured from bank notifications.
  # The bank only gives a free-text "concepto" (the extractors put it in
  # `merchant`), so these are matched on it, never on the amount. Each rule
  # only picks a category the family ALREADY has -- it never creates one --
  # and runs before the family's own Rules (Settings > Rules), which can still
  # override it.
  #   - GNB credits with concept "Pagos" are the fortnightly salary
  #     ("Quincena" in Oct/Sep 2026, Gs. 930.000) -> Salario.
  #   - A concept mentioning RELOJ is a merchandise sale -> Venta de Mercaderías
  #     (confirmed by the owner 2026-12-12 for the Continental transfer
  #     "Transferencia ITAU - Reloj", Gs. 300.000).
  INCOME_CONCEPT_CATEGORY_RULES = [
    { category: "Venta de Mercaderías", match: ->(merchant, _item) { merchant.match?(/\breloj(es)?\b/i) } },
    { category: "Salario", match: ->(merchant, item) { merchant.strip.match?(/\Apagos\z/i) && item.match?(/gnb/i) } }
  ].freeze

  def initialize(params, family: nil, user: nil)
    @account_id = params[:account_id].to_s
    @amount = params[:amount]
    @merchant = params[:merchant].to_s
    @item = params[:item].to_s
    @timestamp = params[:timestamp].to_s
    @raw_text = params[:raw_text].to_s
    @nature = params[:nature].to_s
    @latitude = params[:latitude]
    @longitude = params[:longitude]
    @device = params[:device].presence
    @family = family
    @user = user
  end

  def process
    raise Error, "account_id is required" if @account_id.blank?
    raise Error, "amount is required and must be numeric" if numeric_amount.nil?

    account = resolve_account
    # Same "Unknown account_id" message for both "doesn't exist", "wrong
    # family" and "not writable by this user" so a caller with a valid
    # token can't use this to enumerate which account ids exist in other
    # families or which accounts are restricted from them.
    if account.nil? || (@family.present? && account.family_id != @family.id)
      raise Error, "Unknown account_id: #{@account_id}"
    end

    # Content-level deduplication: Android notification reposts (e.g. grouped
    # SMS threads in Samsung/Google Messages or delayed PendingCaptureStore
    # flushes) can re-send an already-recorded purchase with a fresh client
    # capture timestamp, producing a different `external_id` hash. If an entry
    # from google_play already exists on the same account with the same date,
    # amount, and description, treat it as idempotent (:duplicate).
    transaction = Transaction.new(
      extra: { "raw_text" => @raw_text, "source" => "google_play", "item" => @item }.merge(location_extra)
    )
    TransactionNormalizer.new(family: account.family).apply_to_transaction(
      transaction,
      description: description,
      amount: final_amount,
      currency: account.currency,
      persist: false
    )
    transaction.category ||= fuel_category_for(account.family) || income_concept_category_for(account.family)

    entry = Entry.new(
      account: account,
      date: parsed_date,
      name: description,
      amount: final_amount,
      currency: account.currency,
      source: "google_play",
      external_id: external_id,
      entryable: transaction
    )

    account.with_lock do
      return :duplicate if duplicate_entry_exists?(account)

      Entry.transaction(requires_new: true) do
        entry.save!
      end
    end

    matched_transfer = auto_match_family_transfers(account.family, entry)
    sync_affected_accounts(entry, matched_transfer)
    apply_family_rules(account.family)
    :created
  rescue ActiveRecord::RecordInvalid
    raise unless entry.errors.of_kind?(:external_id, :taken)

    :duplicate
  rescue ActiveRecord::RecordNotUnique
    # Two near-simultaneous duplicate POSTs (a real Tasker retry-after-network-blip
    # scenario) can both pass the app-level uniqueness validation before either
    # commits; the second INSERT then hits the DB's unique index directly. Same
    # idempotent outcome as the ActiveRecord::RecordInvalid case above.
    :duplicate
  end

    private

      def final_amount
        @nature == "income" ? -numeric_amount.abs : numeric_amount.abs
      end

      # Window of +/-1 day (not exact date) because a resend's capture
      # timestamp can land on a different calendar day than the original
      # when the purchase happened close to midnight -- confirmed in
      # production (two "SUPERSEIS" entries, same account/amount/name,
      # inserted 1 second apart, dated 2026-11-04 and 2026-11-05).
      def duplicate_entry_exists?(account)
        account.entries.exists?(
          source: "google_play",
          date: (parsed_date - 1.day)..(parsed_date + 1.day),
          amount: final_amount,
          name: description
        )
      end

      # A restricted family member's writable_by scope is empty of any account
      # they haven't been given write access to -- falls back to a bare
      # Account.find_by(id:) only when no user is passed (background/console
      # callers without a request context), matching the previous behavior for
      # those, but every real webhook request always passes user:.
      def resolve_account
        return Account.find_by(id: @account_id) if @user.nil?

        Account.writable_by(@user).find_by(id: @account_id)
      end

      # Pairs matching outflow + inflow legs across family accounts (e.g. an
      # outgoing Banco Continental transfer push + an incoming Coomecipar push,
      # or a Basa Capital mutual fund redemption + destination bank credit)
      # immediately on webhook ingestion so transfers don't sit as separate
      # income/expense rows until a full sync runs.
      def auto_match_family_transfers(family, entry)
        return nil if family.nil?

        family.auto_match_transfers!
        tx = entry.transaction.reload
        tx.transfer_as_inflow || tx.transfer_as_outflow
      rescue => e
        Rails.logger.error("AndroidPurchase::WebhookProcessor auto transfer match error: #{e.message}")
        nil
      end

      def sync_affected_accounts(entry, matched_transfer)
        if matched_transfer.present?
          matched_transfer.sync_account_later
        else
          entry.sync_account_later
        end
      rescue => e
        Rails.logger.error("AndroidPurchase::WebhookProcessor account sync error: #{e.message}")
      end

      # Best-effort: reuses the same Rules engine the rest of the app uses for
      # merchant-name-based categorization (Settings > Rules), so a Wallet
      # capture ends up categorized exactly like any other transaction would
      # once a matching rule exists -- no separate categorization logic here.
      # Never raises: a rules bug must not turn a successful purchase capture
      # into a 500 for the Android client.
      def apply_family_rules(family)
        family.rules.where(active: true, resource_type: "transaction").find_each do |rule|
          RuleJob.perform_later(rule)
        end
      rescue => e
        Rails.logger.error("AndroidPurchase::WebhookProcessor rule application error: #{e.message}")
      end

      # Auto-categorizes fuel-station purchases into the same "Combustible"
      # category Flota's own FuelLog uses (app/models/fuel_log.rb) -- not a
      # FuelLog itself. A FuelLog requires a fleet_vehicle_id and liters,
      # neither of which a bank notification can supply (it only has an
      # amount and a merchant name, no odometer/liters/vehicle), so fabricating
      # one would mean guessing data that corrupts real fleet records. This is
      # the honest subset of "relate it to Flota" that's actually derivable:
      # correct category, same color/icon, so it shows up grouped with the
      # fleet's own fuel spend -- the vehicle still has to be picked manually
      # if the transaction needs attaching to a specific FuelLog.
      #
      # Only applied for families that actually use Flota (have at least one
      # FleetVehicle) -- a personal (non-fleet) family buying fuel for their
      # own car shouldn't have it silently recategorized out of whatever
      # category/rule they'd normally expect.
      def fuel_category_for(family)
        return nil unless fuel_merchant?
        return nil unless family.fleet_vehicles.exists?

        family.categories.find_or_create_by!(name: "Combustible") do |category|
          category.color = "#f59e0b"
          category.lucide_icon = "fuel"
        end
      end

      def income_concept_category_for(family)
        return nil unless @nature == "income"

        rule = INCOME_CONCEPT_CATEGORY_RULES.find { |candidate| candidate[:match].call(@merchant, @item) }
        rule && family.categories.find_by(name: rule[:category])
      end

      def fuel_merchant?
        merchant_upcase = @merchant.upcase
        FUEL_MERCHANT_KEYWORDS.any? { |keyword| merchant_upcase.include?(keyword) }
      end

      # Device-reported location at the moment the bank notification was
      # captured (a proxy for where the transaction happened, not the real
      # merchant location -- the SMS/push itself never carries coordinates).
      # Both lat/lng must parse as finite floats together or neither is kept;
      # a malformed optional field must never fail the whole webhook, the
      # transaction itself always has to save. Device name has no such
      # pairing requirement.
      def location_extra
        extra = {}
        lat = parsed_coordinate(@latitude)
        lng = parsed_coordinate(@longitude)
        if lat && lng
          extra["latitude"] = lat
          extra["longitude"] = lng
        end
        extra["device"] = @device if @device.present?
        extra
      end

      def parsed_coordinate(value)
        return nil if value.blank?

        parsed = Float(value)
        parsed.finite? ? parsed : nil
      rescue ArgumentError, TypeError
        nil
      end

      def numeric_amount
        BigDecimal(normalized_amount_string)
      rescue ArgumentError, TypeError
        nil
      end

      # Normalizes raw string amounts sent by Tasker/Google Wallet notifications into standard decimal string format.
      # Notifications arrive with varying number formats depending on currency and locale:
      #   - "150.000"       -> dot-thousands, PYG style (whole guaranies: 150000)
      #   - "1.250.000"     -> multi-group dot-thousands (1250000)
      #   - "112,000"       -> comma-thousands (112000)
      #   - "1,250,000"     -> multi-group comma-thousands (1250000)
      #   - "1.250.000,50"  -> LatAm format (dot thousands, comma decimal: 1250000.50)
      #   - "1,250,000.50"  -> US format (comma thousands, dot decimal: 1250000.50)
      #   - "12.50" / "12.5"-> standard decimal (12.50 / 12.5)
      #   - "12,50" / "12,5"-> comma decimal (12.50 / 12.5)
      #   - "7500" / 50000  -> integer numbers
      #
      # Disambiguation Heuristic:
      # 1. Both separators present ('.' and ','):
      #    - Whichever separator appears last is the decimal separator.
      #    - If ',' is last (e.g. "1.250.000,50"): remove all '.', replace ',' with '.'.
      #    - If '.' is last (e.g. "1,250,000.50"): remove all ','.
      # 2. Multiple occurrences of a separator:
      #    - Multiple '.' (e.g. "1.250.000") or ',' (e.g. "1,250,000") means it's a thousands separator.
      # 3. Single separator with multiple groups (split by separator):
      #    - If the last group after the separator has exactly 3 digits (and there's more than 1 group,
      #      e.g. "150.000" or "112,000"): thousands separator. Remove the separator.
      #    - If the last group has 1-2 digits (e.g. "12.50" or "12,50"): decimal separator.
      #      Keep '.' or convert ',' to '.'.
      def normalized_amount_string
        str = @amount.to_s.strip
        return str if str.empty?

        has_dot = str.include?(".")
        has_comma = str.include?(",")

        if has_dot && has_comma
          last_dot = str.rindex(".")
          last_comma = str.rindex(",")
          if last_comma > last_dot
            str.delete(".").sub(",", ".")
          else
            str.delete(",")
          end
        elsif has_dot
          if str.count(".") > 1
            str.delete(".")
          else
            groups = str.split(".")
            if groups.size > 1 && groups.last.length == 3
              str.delete(".")
            elsif groups.size > 1 && groups.last.length <= 2
              str
            else
              str
            end
          end
        elsif has_comma
          if str.count(",") > 1
            str.delete(",")
          else
            groups = str.split(",")
            if groups.size > 1 && groups.last.length == 3
              str.delete(",")
            elsif groups.size > 1 && groups.last.length <= 2
              str.sub(",", ".")
            else
              str
            end
          end
        else
          str
        end
      end

      # Deliberately excludes account_id: the DB unique index
      # (index_entries_on_account_source_and_external_id) already scopes by
      # account_id, so the same amount/timestamp/merchant hitting two
      # different accounts (not currently possible -- one account per Tasker
      # profile) would not collide across accounts.
      def external_id
        Digest::SHA256.hexdigest("#{@amount}|#{@timestamp}|#{@merchant}")
      end

      def parsed_date
        Time.zone.parse(@timestamp)&.to_date || Date.current
      rescue ArgumentError, TypeError
        Date.current
      end

      def description
        [ @merchant, @item ].reject(&:blank?).join(" - ").presence || "Google Play"
      end
end
