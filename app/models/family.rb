class Family < ApplicationRecord
  include Syncable, AutoTransferMatchable, Subscribeable, VectorSearchable
  include PlaidConnectable, SimplefinConnectable, LunchflowConnectable, EnableBankingConnectable
  include CoinbaseConnectable, BinanceConnectable, CoinstatsConnectable, SnaptradeConnectable, MercuryConnectable, SophtronConnectable
  include IndexaCapitalConnectable

  DATE_FORMATS = [
    [ "MM-DD-YYYY", "%m-%d-%Y" ],
    [ "DD.MM.YYYY", "%d.%m.%Y" ],
    [ "DD-MM-YYYY", "%d-%m-%Y" ],
    [ "YYYY-MM-DD", "%Y-%m-%d" ],
    [ "DD/MM/YYYY", "%d/%m/%Y" ],
    [ "YYYY/MM/DD", "%Y/%m/%d" ],
    [ "MM/DD/YYYY", "%m/%d/%Y" ],
    [ "D/MM/YYYY", "%e/%m/%Y" ],
    [ "YYYY.MM.DD", "%Y.%m.%d" ],
    [ "YYYYMMDD", "%Y%m%d" ]
  ].freeze


  MONIKERS = [ "Family", "Group" ].freeze
  ASSISTANT_TYPES = %w[builtin external].freeze
  SHARING_DEFAULTS = %w[shared private].freeze

  has_many :users, dependent: :destroy
  has_many :accounts, dependent: :destroy
  has_many :invitations, dependent: :destroy

  has_many :imports, dependent: :destroy
  has_many :statement_imports, dependent: :destroy
  has_many :family_exports, dependent: :destroy
  has_many :fleet_vehicles, dependent: :destroy
  has_many :sales, dependent: :destroy
  has_many :purchase_orders, dependent: :destroy
  has_many :goals, dependent: :destroy

  has_many :entries, through: :accounts
  has_many :transactions, through: :accounts
  has_many :rules, dependent: :destroy
  has_many :trades, through: :accounts
  has_many :holdings, through: :accounts

  has_many :tags, dependent: :destroy
  has_many :categories, dependent: :destroy
  has_many :merchants, dependent: :destroy, class_name: "FamilyMerchant"
  has_many :merchant_aliases, dependent: :destroy
  has_many :merchant_catalog_items, dependent: :destroy

  has_many :budgets, dependent: :destroy
  has_many :budget_categories, through: :budgets
  has_many :watchlist_items, dependent: :destroy
  has_many :watched_securities, through: :watchlist_items, source: :security

  has_many :llm_usages, dependent: :destroy
  has_many :recurring_transactions, dependent: :destroy
  has_many :products, dependent: :destroy

  validates :locale, inclusion: { in: I18n.available_locales.map(&:to_s) }
  validates :date_format, inclusion: { in: DATE_FORMATS.map(&:last) }
  validates :month_start_day, inclusion: { in: 1..28 }
  validates :moniker, inclusion: { in: MONIKERS }
  validates :assistant_type, inclusion: { in: ASSISTANT_TYPES }
  validates :default_account_sharing, inclusion: { in: SHARING_DEFAULTS }

  before_validation :normalize_enabled_currencies!

  def primary_currency_code
    normalize_currency_code(currency) || "USD"
  end

  def custom_enabled_currencies?
    enabled_currencies.present?
  end

  def enabled_currency_codes(extra: [])
    selected_codes = if custom_enabled_currencies?
      [ primary_currency_code, *Array(enabled_currencies) ]
    else
      Money::Currency.as_options.map(&:iso_code)
    end

    normalize_currency_codes([ *selected_codes, *Array(extra) ])
  end

  def enabled_currency_objects(extra: [])
    enabled_currency_codes(extra:).map { |code| Money::Currency.new(code) }
  end

  def secondary_enabled_currency_objects(extra: [])
    enabled_currency_objects(extra:).reject { |currency| currency.iso_code == primary_currency_code }
  end


  def moniker_label
    moniker.presence || "Family"
  end

  def moniker_label_plural
    moniker_label == "Group" ? "Groups" : "Families"
  end

  def share_all_by_default?
    default_account_sharing == "shared"
  end

  def uses_custom_month_start?
    month_start_day != 1
  end

  def custom_month_start_for(date)
    if date.day >= month_start_day
      Date.new(date.year, date.month, month_start_day)
    else
      previous_month = date - 1.month
      Date.new(previous_month.year, previous_month.month, month_start_day)
    end
  end

  def custom_month_end_for(date)
    start_date = custom_month_start_for(date)
    next_month_start = start_date + 1.month
    next_month_start - 1.day
  end

  def current_custom_month_period
    start_date = custom_month_start_for(Date.current)
    end_date = custom_month_end_for(Date.current)
    Period.custom(start_date: start_date, end_date: end_date)
  end

  def assigned_merchants
    merchant_ids = transactions.where.not(merchant_id: nil).pluck(:merchant_id).uniq
    Merchant.where(id: merchant_ids)
  end

  def available_merchants
    assigned_ids = transactions.where.not(merchant_id: nil).pluck(:merchant_id).uniq
    recently_unlinked_ids = FamilyMerchantAssociation
      .where(family: self)
      .recently_unlinked
      .pluck(:merchant_id)
    family_merchant_ids = merchants.pluck(:id)
    Merchant.where(id: (assigned_ids + recently_unlinked_ids + family_merchant_ids).uniq)
  end

  def assigned_merchants_for(user)
    merchant_ids = Transaction.joins(:entry)
      .where(entries: { account_id: accounts.accessible_by(user).select(:id) })
      .where.not(merchant_id: nil)
      .distinct
      .pluck(:merchant_id)
    Merchant.where(id: merchant_ids)
  end

  def available_merchants_for(user)
    assigned_ids = Transaction.joins(:entry)
      .where(entries: { account_id: accounts.accessible_by(user).select(:id) })
      .where.not(merchant_id: nil)
      .distinct
      .pluck(:merchant_id)
    recently_unlinked_ids = FamilyMerchantAssociation
      .where(family: self)
      .recently_unlinked
      .pluck(:merchant_id)
    family_merchant_ids = merchants.pluck(:id)
    Merchant.where(id: (assigned_ids + recently_unlinked_ids + family_merchant_ids).uniq)
  end

  def auto_categorize_transactions_later(transactions, rule_run_id: nil)
    AutoCategorizeJob.perform_later(self, transaction_ids: transactions.pluck(:id), rule_run_id: rule_run_id)
  end

  def auto_categorize_transactions(transaction_ids)
    AutoCategorizer.new(self, transaction_ids: transaction_ids).auto_categorize
  end

  def auto_detect_transaction_merchants_later(transactions, rule_run_id: nil)
    AutoDetectMerchantsJob.perform_later(self, transaction_ids: transactions.pluck(:id), rule_run_id: rule_run_id)
  end

  def auto_detect_transaction_merchants(transaction_ids)
    AutoMerchantDetector.new(self, transaction_ids: transaction_ids).auto_detect
  end

  def balance_sheet(user: Current.user)
    @balance_sheet_by_user ||= {}
    @balance_sheet_by_user[[ user&.id, Current.active_financial_scope ]] ||= BalanceSheet.new(self, user: user)
  end

  def income_statement(user: Current.user)
    @income_statement_by_user ||= {}
    @income_statement_by_user[[ user&.id, Current.active_financial_scope ]] ||= IncomeStatement.new(self, user: user)
  end

  # Returns the Investment Contributions category for this family, creating it if it doesn't exist.
  # This is used for auto-categorizing transfers to investment accounts.
  # Always uses the family's locale to ensure consistent category naming across all users.
  def investment_contributions_category
    find_or_create_system_category(
      all_names: Category.all_investment_contributions_names,
      target_name_proc: -> { Category.investment_contributions_name },
      color: "#0d9488",
      lucide_icon: "trending-up"
    )
  end

  # Returns the Investment Withdrawals category for this family, creating it if it doesn't exist.
  # Used for auto-categorizing withdrawals from investment accounts.
  def investment_withdrawals_category
    find_or_create_system_category(
      all_names: Category.all_investment_withdrawals_names,
      target_name_proc: -> { Category.investment_withdrawals_name },
      color: "#f59e0b",
      lucide_icon: "trending-down"
    )
  end

  # Returns the Loan Payments category for this family, creating it if it doesn't exist.
  # Used for auto-categorizing payments to loan accounts.
  def loan_payments_category
    find_or_create_system_category(
      all_names: Category.all_loan_payments_names,
      target_name_proc: -> { Category.loan_payments_name },
      color: "#e11d48",
      lucide_icon: "credit-card"
    )
  end

  # Returns account IDs for tax-advantaged accounts (401k, IRA, HSA, etc.)
  # Used to exclude these accounts from budget/cashflow calculations.
  # Tax-advantaged accounts are retirement savings, not daily expenses.
  def tax_advantaged_account_ids
    @tax_advantaged_account_ids ||= begin
      # Investment accounts derive tax_treatment from subtype
      tax_advantaged_subtypes = Investment::SUBTYPES.select do |_, meta|
        meta[:tax_treatment].in?(%i[tax_deferred tax_exempt tax_advantaged])
      end.keys

      investment_ids = accounts
        .joins("INNER JOIN investments ON investments.id = accounts.accountable_id AND accounts.accountable_type = 'Investment'")
        .where(investments: { subtype: tax_advantaged_subtypes })
        .pluck(:id)

      # Crypto accounts have an explicit tax_treatment column
      crypto_ids = accounts
        .joins("INNER JOIN cryptos ON cryptos.id = accounts.accountable_id AND accounts.accountable_type = 'Crypto'")
        .where(cryptos: { tax_treatment: %w[tax_deferred tax_exempt] })
        .pluck(:id)

      investment_ids + crypto_ids
    end
  end

  def investment_statement(user: Current.user)
    InvestmentStatement.new(self, user: user)
  end

  def eu?
    country != "US" && country != "CA"
  end

  def requires_securities_data_provider?
    # If family has any trades, they need a provider for historical prices
    trades.any?
  end

  def requires_exchange_rates_data_provider?
    # If family has any accounts not denominated in the family's currency, they need a provider for historical exchange rates
    return true if accounts.where.not(currency: self.currency).any?

    # If family has any entries in different currencies, they need a provider for historical exchange rates
    uniq_currencies = entries.pluck(:currency).uniq
    return true if uniq_currencies.count > 1
    return true if uniq_currencies.count > 0 && uniq_currencies.first != self.currency

    false
  end

  def missing_data_provider?
    (requires_securities_data_provider? && Security.provider.nil?) ||
    (requires_exchange_rates_data_provider? && ExchangeRate.provider.nil?)
  end

  # Returns securities with plan restrictions for a specific provider
  # @param provider [String] The provider name (e.g., "TwelveData")
  # @return [Array<Hash>] Array of hashes with ticker, name, required_plan, provider
  def securities_with_plan_restrictions(provider:)
    security_ids = trades.joins(:security).pluck("securities.id").uniq
    return [] if security_ids.empty?

    restrictions = Security.plan_restrictions_for(security_ids, provider: provider)
    return [] if restrictions.empty?

    Security.where(id: restrictions.keys).map do |security|
      restriction = restrictions[security.id]
      {
        ticker: security.ticker,
        name: security.name,
        required_plan: restriction[:required_plan],
        provider: restriction[:provider]
      }
    end
  end

  # NOTE: this used to dispatch these lookups via .load_async, but entries
  # and accounts both have FORCE ROW LEVEL SECURITY -- Rails' async query
  # executor runs the query on a different pooled connection than the one
  # RlsContext.set_family set app.current_family_id on, so the async
  # connection sees zero rows regardless of real data. That silently
  # emptied every family-scoped async_query_executor call downstream
  # (found live: it blanked the whole dashboard and /budgets). Left
  # deliberately synchronous; do not re-add .load_async here without also
  # setting app.current_family_id on whatever connection the executor
  # thread checks out.
  def preload_cache_versions_async(date_range: nil)
  end

  def oldest_entry_date
    @oldest_entry_date ||= if defined?(@async_oldest_entry) && @async_oldest_entry
      @async_oldest_entry.first&.date || Date.current
    else
      entries.order(:date).pick(:date) || Date.current
    end
  end

  # Used for invalidating family / balance sheet related aggregation queries
  def build_cache_key(key, invalidate_on_data_updates: false)
    # Our data sync process updates this timestamp whenever any family account successfully completes a data update.
    # By including it in the cache key, we can expire caches every time family account data changes.
    data_invalidation_key = invalidate_on_data_updates ? latest_sync_completed_at : nil

    [
      id,
      key,
      data_invalidation_key,
      accounts_cache_version
    ].compact.join("_")
  end

  def entries_max_updated_at
    @entries_max_updated_at ||= if defined?(@async_entries_max) && @async_entries_max
      @async_entries_max.first&.updated_at
    else
      entries.maximum(:updated_at)
    end
  end

  # Used for invalidating entry related aggregation queries
  #
  # Includes the row count alongside the max updated_at: a destroyed entry
  # doesn't bump any surviving row's updated_at, so the timestamp alone can't
  # detect a deletion. The count does.
  def entries_cache_version(date_range: nil)
    if date_range
      @entries_cache_version_by_range ||= {}
      @entries_cache_version_by_range[date_range] ||= begin
        scope = entries.where(date: date_range)
        if defined?(@async_entries_range_max) && @async_entries_range_max && @async_entries_range_max[date_range]
          ts = @async_entries_range_max[date_range].first&.updated_at
          "#{ts.present? ? ts.to_i : 0}-#{scope.count}"
        else
          ts, cnt = scope.pick(Arel.sql("MAX(entries.updated_at), COUNT(*)"))
          "#{ts.present? ? ts.to_i : 0}-#{cnt.to_i}"
        end
      end
    else
      @entries_cache_version ||= begin
        if defined?(@entries_max_updated_at) || (defined?(@async_entries_max) && @async_entries_max)
          ts = entries_max_updated_at
          "#{ts.present? ? ts.to_i : 0}-#{entries.count}"
        else
          ts, cnt = entries.pick(Arel.sql("MAX(entries.updated_at), COUNT(*)"))
          @entries_max_updated_at = ts
          "#{ts.present? ? ts.to_i : 0}-#{cnt.to_i}"
        end
      end
    end
  end

  def entries_coarse_cache_version
    @entries_coarse_cache_version ||= begin
      ts = entries_max_updated_at
      ts.present? ? ts.to_date.to_s : "0"
    end
  end

  # Memoized per-request so repeated fragment cache key builds (once per
  # sidebar account group) don't each re-run this query.
  def accounts_cache_version
    @accounts_cache_version ||= if defined?(@async_accounts_max) && @async_accounts_max
      @async_accounts_max.first&.updated_at
    else
      accounts.maximum(:updated_at)
    end
  end

  def exchange_rates_cache_version
    @exchange_rates_cache_version ||= begin
      ts, cnt = ExchangeRate.pick(Arel.sql("MAX(exchange_rates.updated_at), COUNT(*)"))
      "#{Date.current.iso8601}-#{ts.present? ? ts.to_i : 0}-#{cnt.to_i}"
    end
  end

  def self_hoster?
    Rails.application.config.app_mode.self_hosted?
  end

  def savings_inflow_velocity(range: 30.days.ago.to_date..Date.current, account_ids: nil)
    ids = account_ids || goal_linked_account_ids
    return 0 if ids.empty?

    net = Entry
      .joins("INNER JOIN transactions ON transactions.id = entries.entryable_id AND entries.entryable_type = 'Transaction'")
      .where(account_id: ids, date: range)
      .where(excluded: false)
      .merge(Transaction.excluding_pending)
      .sum(:amount)

    -net.to_d
  end

  def savings_inflow_windows(window_days: 30, now: Date.current)
    ids = goal_linked_account_ids
    {
      current: savings_inflow_velocity(range: (now - window_days)..now, account_ids: ids),
      prior:   savings_inflow_velocity(range: (now - 2 * window_days)..(now - window_days - 1), account_ids: ids)
    }
  end

  def sync_inventory_account!
    return unless business_mode_enabled

    account = accounts.find_or_create_by!(name: "Mercadería", accountable_type: "OtherAsset") do |acc|
      acc.accountable = OtherAsset.new
      acc.currency = self.currency
      acc.balance = 0
      acc.financial_scope = "business"
    end
    account.update!(financial_scope: "business") unless account.business_scope?

    balances_by_currency = products.group(:currency).sum("stock * buy_price")

    total_balance = 0

    upcased_currencies = balances_by_currency.keys.map { |c| c&.upcase }
    rates = ExchangeRate.rates_for(upcased_currencies, to: self.currency&.upcase)

    balances_by_currency.each do |currency, amount|
      rate = rates[currency&.upcase] || 1
      total_balance += amount * rate
    end

    # account.balance is a cached/derived value that Account::Syncer recomputes
    # from the account's valuation anchors - a plain `update!(balance:)` gets
    # silently overwritten back to 0 the next time the account syncs, since an
    # OtherAsset account with no anchor has no valuation history to derive from.
    # set_current_balance creates/updates that anchor so the value sticks.
    account.set_current_balance(total_balance)
  end

  private
    # Depository/investment accounts linked to this family's goals.
    def goal_linked_account_ids
      @goal_linked_account_ids ||= accounts
        .joins(:goal_accounts)
        .where(goal_accounts: { goal_id: goals.select(:id) })
        .distinct
        .pluck(:id)
    end

    def normalize_enabled_currencies!
      if enabled_currencies.blank?
        self.enabled_currencies = nil
        return
      end

      normalized_codes = normalize_currency_codes([ primary_currency_code, *Array(enabled_currencies) ])
      all_codes = Money::Currency.as_options.map(&:iso_code)
      all_selected = normalized_codes.size == all_codes.size && (normalized_codes - all_codes).empty?
      self.enabled_currencies = all_selected ? nil : normalized_codes
    end

    def normalize_currency_codes(values)
      Array(values).filter_map { |value| normalize_currency_code(value) }.uniq
    end

    def normalize_currency_code(value)
      return if value.blank?

      Money::Currency.new(value).iso_code
    rescue Money::Currency::UnknownCurrencyError, ArgumentError
      nil
    end

    def find_or_create_system_category(all_names:, target_name_proc:, color:, lucide_icon:)
      legacy = categories.where(name: all_names).order(:created_at).to_a

      if legacy.any?
        keeper = legacy.first
        duplicates = legacy[1..]

        if duplicates.any?
          duplicate_ids = duplicates.map(&:id)
          categories.where(parent_id: duplicate_ids).update_all(parent_id: keeper.id)
          Transaction.where(category_id: duplicate_ids).update_all(category_id: keeper.id)
          BudgetCategory.where(category_id: duplicate_ids).update_all(category_id: keeper.id)
          categories.where(id: duplicate_ids).delete_all
        end

        I18n.with_locale(locale) do
          correct_name = target_name_proc.call
          keeper.update!(name: correct_name) unless keeper.name == correct_name
        end
        return keeper
      end

      I18n.with_locale(locale) do
        categories.find_or_create_by!(name: target_name_proc.call) do |cat|
          cat.color = color
          cat.lucide_icon = lucide_icon
        end
      end
    rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
      I18n.with_locale(locale) do
        categories.find_by!(name: target_name_proc.call)
      end
    end
end
