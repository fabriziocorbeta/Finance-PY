module Family::AutoTransferMatchable
  def transfer_match_candidates(date_window: 4, exchange_rate_tolerance: 0.1, enforce_exchange_rate: true)
    cross_currency_condition = if enforce_exchange_rate
      "inflow_candidates.currency <> outflow_candidates.currency AND
          ABS(inflow_candidates.amount / NULLIF(outflow_candidates.amount * exchange_rates.rate, 0)) BETWEEN #{1 - exchange_rate_tolerance} AND #{1 + exchange_rate_tolerance}"
    else
      "inflow_candidates.currency <> outflow_candidates.currency"
    end

    Entry.select([
      "inflow_candidates.entryable_id as inflow_transaction_id",
      "outflow_candidates.entryable_id as outflow_transaction_id",
      "ABS(inflow_candidates.date - outflow_candidates.date) as date_diff"
    ]).from("entries inflow_candidates")
      .joins("
        JOIN entries outflow_candidates ON (
          inflow_candidates.amount < 0 AND
          outflow_candidates.amount > 0 AND
          inflow_candidates.account_id <> outflow_candidates.account_id AND
          inflow_candidates.date BETWEEN outflow_candidates.date - #{date_window.to_i} AND outflow_candidates.date + #{date_window.to_i}
        )
      ").joins("
        LEFT JOIN transfers existing_transfers ON (
          existing_transfers.inflow_transaction_id = inflow_candidates.entryable_id OR
          existing_transfers.outflow_transaction_id = outflow_candidates.entryable_id
        )
      ")
      .joins("LEFT JOIN rejected_transfers ON (
        rejected_transfers.inflow_transaction_id = inflow_candidates.entryable_id AND
        rejected_transfers.outflow_transaction_id = outflow_candidates.entryable_id
      )")
      .joins("LEFT JOIN exchange_rates ON (
        exchange_rates.date = outflow_candidates.date AND
        exchange_rates.from_currency = outflow_candidates.currency AND
        exchange_rates.to_currency = inflow_candidates.currency
      )")
      .joins("JOIN accounts inflow_accounts ON inflow_accounts.id = inflow_candidates.account_id")
      .joins("JOIN accounts outflow_accounts ON outflow_accounts.id = outflow_candidates.account_id")
      .where("inflow_accounts.family_id = ? AND outflow_accounts.family_id = ?", self.id, self.id)
      .where("inflow_accounts.status IN ('draft', 'active')")
      .where("outflow_accounts.status IN ('draft', 'active')")
      .where("inflow_candidates.entryable_type = 'Transaction' AND outflow_candidates.entryable_type = 'Transaction'")
      .where("
        (
          inflow_candidates.currency = outflow_candidates.currency AND
          inflow_candidates.amount = -outflow_candidates.amount
        ) OR (
          #{cross_currency_condition}
        )
      ")
      .where(existing_transfers: { id: nil })
      .order("date_diff ASC") # Closest matches first
  end

  def auto_match_transfers!
    # Exclude already matched transfers
    candidates_scope = transfer_match_candidates.where(rejected_transfers: { id: nil })

    # Track which transactions we've already matched to avoid duplicates
    used_transaction_ids = Set.new

    candidates = []

    Transfer.transaction do
      candidates_scope.each do |match|
        next if used_transaction_ids.include?(match.inflow_transaction_id) ||
               used_transaction_ids.include?(match.outflow_transaction_id)

        begin
          Transfer.find_or_create_by!(
            inflow_transaction_id: match.inflow_transaction_id,
            outflow_transaction_id: match.outflow_transaction_id,
          )
        rescue ActiveRecord::RecordNotUnique
          # Another concurrent job created the transfer; safe to ignore
        end

        inflow_transaction = Transaction.find(match.inflow_transaction_id)
        outflow_transaction = Transaction.find(match.outflow_transaction_id)

        source_account = outflow_transaction.entry.account
        destination_account = inflow_transaction.entry.account
        outflow_kind = matched_outflow_kind_for(source_account: source_account, destination_account: destination_account)
        inflow_transaction.update!(kind: "funds_movement")

        outflow_attrs = { kind: outflow_kind }
        activity_label = matched_investment_activity_label_for(
          kind: outflow_kind,
          source_account: source_account,
          destination_account: destination_account
        )
        outflow_attrs[:investment_activity_label] = activity_label if activity_label.present? && outflow_transaction.investment_activity_label.blank?

        if outflow_transaction.category_id.blank?
          auto_category = Transfer.auto_category_for(
            kind: outflow_kind,
            source_account: source_account,
            destination_account: destination_account
          )
          outflow_attrs[:category] = auto_category if auto_category.present?
        end
        outflow_transaction.update!(outflow_attrs)

        used_transaction_ids << match.inflow_transaction_id
        used_transaction_ids << match.outflow_transaction_id
      end
    end
  end

  private
    def matched_outflow_kind_for(source_account:, destination_account:)
      source_is_investment = source_account.investment? || source_account.crypto?
      destination_is_investment = destination_account.investment? || destination_account.crypto?

      if destination_account.loan?
        "loan_payment"
      elsif destination_account.credit_card? || destination_account.liability?
        "cc_payment"
      elsif (destination_is_investment && !source_is_investment) || (source_is_investment && !destination_is_investment)
        "investment_contribution"
      elsif source_account.receivable?
        "receivable_collection"
      else
        "funds_movement"
      end
    end

    def matched_investment_activity_label_for(kind:, source_account:, destination_account:)
      return nil unless kind == "investment_contribution"

      source_is_investment = source_account.investment? || source_account.crypto?
      destination_is_investment = destination_account.investment? || destination_account.crypto?

      if destination_is_investment && !source_is_investment
        "Contribution"
      elsif source_is_investment && !destination_is_investment
        "Withdrawal"
      end
    end
end
