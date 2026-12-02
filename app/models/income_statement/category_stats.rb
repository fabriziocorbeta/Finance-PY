class IncomeStatement::CategoryStats
  DEFAULT_LOOKBACK_MONTHS = 12

  def initialize(family, interval: "month", account_ids: nil, lookback_months: DEFAULT_LOOKBACK_MONTHS)
    @family = family
    @interval = interval
    @account_ids = account_ids
    @lookback_months = lookback_months
  end

  def call
    return [] if @account_ids&.empty?

    ActiveRecord::Base.connection.select_all(sanitized_query_sql).map do |row|
      StatRow.new(
        category_id: row["category_id"],
        classification: row["classification"],
        median: row["median"],
        avg: row["avg"]
      )
    end
  end

  private
    StatRow = Data.define(:category_id, :classification, :median, :avg)

    def sanitized_query_sql
      ActiveRecord::Base.sanitize_sql_array([
        query_sql,
        sql_params
      ])
    end

    def sql_params
      params = {
        target_currency: @family.currency,
        interval: @interval,
        family_id: @family.id
      }

      params[:start_date] = @lookback_months.months.ago.to_date.beginning_of_month if @lookback_months.present?

      ids = @family.tax_advantaged_account_ids
      params[:tax_advantaged_account_ids] = ids if ids.present?

      params
    end

    def lookback_sql
      return "" if @lookback_months.nil?
      "AND ae.date >= :start_date"
    end

    def budget_excluded_kinds_sql
      @budget_excluded_kinds_sql ||= Transaction::BUDGET_EXCLUDED_KINDS.map { |k| "'#{k}'" }.join(", ")
    end

    def budget_excluded_labels_sql
      @budget_excluded_labels_sql ||= Transaction.budget_excluded_labels_sql
    end

    def pending_providers_sql
      Transaction.pending_providers_sql("t")
    end

    def exclude_tax_advantaged_sql
      ids = @family.tax_advantaged_account_ids
      return "" if ids.empty?
      "AND a.id NOT IN (:tax_advantaged_account_ids)"
    end

    def scope_to_account_ids_sql
      return "" if @account_ids.nil?
      ActiveRecord::Base.sanitize_sql([ "AND a.id IN (?)", @account_ids ])
    end

    def query_sql
      <<~SQL
        WITH period_totals AS (
          SELECT
            c.id as category_id,
            c.parent_id as parent_category_id,
            date_trunc(:interval, ae.date) as period,
            CASE WHEN t.kind IN ('investment_contribution', 'loan_payment') THEN 'expense' WHEN ae.amount < 0 THEN 'income' ELSE 'expense' END as classification,
            SUM(CASE WHEN t.kind IN ('investment_contribution', 'loan_payment') THEN ABS(ae.amount * COALESCE(er.rate, 1)) ELSE ae.amount * COALESCE(er.rate, 1) END) as total
          FROM transactions t
          JOIN entries ae ON ae.entryable_id = t.id AND ae.entryable_type = 'Transaction'
          JOIN accounts a ON a.id = ae.account_id
          LEFT JOIN categories c ON c.id = t.category_id
          LEFT JOIN exchange_rates er ON (
            er.date = ae.date AND
            er.from_currency = ae.currency AND
            er.to_currency = :target_currency
          )
          WHERE a.family_id = :family_id
            AND t.kind NOT IN (#{budget_excluded_kinds_sql})
            AND (t.investment_activity_label IS NULL OR t.investment_activity_label NOT IN (#{budget_excluded_labels_sql}))
            AND ae.excluded = false
            #{pending_providers_sql}
            #{exclude_tax_advantaged_sql}
            #{scope_to_account_ids_sql}
            #{lookback_sql}
          GROUP BY c.id, c.parent_id, period, CASE WHEN t.kind IN ('investment_contribution', 'loan_payment') THEN 'expense' WHEN ae.amount < 0 THEN 'income' ELSE 'expense' END
        ),
        rolled_up_period_totals AS (
          -- Roll up direct parent + all subcategory totals per period into the parent category
          SELECT
            COALESCE(parent_category_id, category_id) as category_id,
            period,
            classification,
            SUM(total) as total
          FROM period_totals
          GROUP BY COALESCE(parent_category_id, category_id), period, classification

          UNION ALL

          -- Keep individual subcategory totals per period
          SELECT
            category_id,
            period,
            classification,
            total
          FROM period_totals
          WHERE parent_category_id IS NOT NULL
        )
        SELECT
          category_id,
          classification,
          ABS(PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY total)) as median,
          ABS(AVG(total)) as avg
        FROM rolled_up_period_totals
        GROUP BY category_id, classification;
      SQL
    end
end
