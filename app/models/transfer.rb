class Transfer < ApplicationRecord
  include Encryptable

  # User-entered free text: encrypted at rest (owner/DB-leak protection). Not queried in SQL.
  if encryption_ready?
    encrypts :notes
  end

  belongs_to :inflow_transaction, class_name: "Transaction"
  belongs_to :outflow_transaction, class_name: "Transaction"

  enum :status, { pending: "pending", confirmed: "confirmed" }

  validates :inflow_transaction_id, uniqueness: true
  validates :outflow_transaction_id, uniqueness: true

  validate :transfer_has_different_accounts
  validate :transfer_has_opposite_amounts
  validate :transfer_within_date_range
  validate :transfer_has_same_family

  class << self
    def kind_for_account(account)
      if account.loan?
        "loan_payment"
      elsif account.receivable?
        "receivable_collection"
      elsif account.credit_card?
        "cc_payment"
      elsif account.investment? || account.crypto?
        "investment_contribution"
      elsif account.liability?
        "cc_payment"
      else
        "funds_movement"
      end
    end

    # Returns the default system category for an outflow transfer transaction
    # based on its kind and source/destination account types.
    def auto_category_for(kind:, source_account:, destination_account:)
      family = source_account.family

      case kind
      when "loan_payment"
        family.loan_payments_category
      when "investment_contribution"
        dest_is_investment = destination_account.investment? || destination_account.crypto?
        src_is_investment = source_account.investment? || source_account.crypto?

        if dest_is_investment && !src_is_investment
          family.investment_contributions_category
        elsif src_is_investment && !dest_is_investment
          family.investment_withdrawals_category
        end
      end
    end
  end

  def reject!
    Transfer.transaction do
      RejectedTransfer.find_or_create_by!(inflow_transaction_id: inflow_transaction_id, outflow_transaction_id: outflow_transaction_id)
      destroy!
    end
  end

  # Once transfer is destroyed, we need to mark the denormalized kind fields on the transactions
  def destroy!
    Transfer.transaction do
      inflow_transaction.update!(kind: "standard")
      outflow_transaction.update!(kind: "standard")
      super
    end
  end

  def confirm!
    update!(status: "confirmed")
  end

  def settle!(inflow_amount: nil, inflow_date: nil)
    Transfer.transaction do
      inflow_entry = inflow_transaction.entry
      entry_updates = {}

      if inflow_amount.present?
        parsed_amount = inflow_amount.to_d
        raise ArgumentError, "inflow_amount must be greater than 0" unless parsed_amount > 0

        entry_updates[:amount] = -parsed_amount.abs
        entry_updates[:user_modified] = true
      end

      if inflow_date.present?
        entry_updates[:date] = inflow_date.is_a?(Date) ? inflow_date : Date.parse(inflow_date.to_s)
        entry_updates[:user_modified] = true
      end

      inflow_entry.update!(entry_updates) if entry_updates.any?
      update!(status: "confirmed")
      sync_account_later if entry_updates.any?
    end
  end

  def multi_currency?
    from_account.present? && to_account.present? && from_account.currency != to_account.currency
  end

  def effective_exchange_rate
    outflow_abs = outflow_transaction&.entry&.amount&.abs
    inflow_abs = inflow_transaction&.entry&.amount&.abs
    return nil unless outflow_abs&.positive? && inflow_abs&.positive?

    inflow_abs / outflow_abs
  end

  def inverse_exchange_rate
    rate = effective_exchange_rate
    return nil unless rate&.positive?

    1.to_d / rate
  end

  def date
    inflow_transaction.entry.date
  end

  def sync_account_later
    inflow_transaction&.entry&.sync_account_later
    outflow_transaction&.entry&.sync_account_later
  end

  def to_account
    inflow_transaction&.entry&.account
  end

  def from_account
    outflow_transaction&.entry&.account
  end

  def amount_abs
    inflow_transaction&.entry&.amount_money&.abs
  end

  def name
    acc = to_account
    if payment?
      acc ? "Payment to #{acc.name}" : "Payment"
    else
      acc ? "Transfer to #{acc.name}" : "Transfer"
    end
  end

  def payment?
    to_account&.liability?
  end

  def loan_payment?
    outflow_transaction&.kind == "loan_payment"
  end

  def liability_payment?
    outflow_transaction&.kind == "cc_payment"
  end

  def regular_transfer?
    outflow_transaction&.kind == "funds_movement"
  end

  def transfer_type
    return "loan_payment" if loan_payment?
    return "liability_payment" if liability_payment?
    "transfer"
  end

  def categorizable?
    to_account&.accountable_type == "Loan"
  end

  def investment_transfer?
    src = from_account&.investment? || from_account&.crypto?
    dest = to_account&.investment? || to_account&.crypto?
    src != dest
  end

  def investment_contribution_classified?
    outflow_transaction&.kind == "investment_contribution"
  end

  def reclassify_investment_flow!(as_investment:)
    return unless investment_transfer?

    if ActiveModel::Type::Boolean.new.cast(as_investment)
      dest_is_investment = to_account.investment? || to_account.crypto?
      outflow_transaction.update!(
        kind: "investment_contribution",
        category: Transfer.auto_category_for(
          kind: "investment_contribution",
          source_account: from_account,
          destination_account: to_account
        ),
        investment_activity_label: dest_is_investment ? "Contribution" : "Withdrawal"
      )
    else
      outflow_transaction.update!(
        kind: "funds_movement",
        category_id: nil,
        investment_activity_label: nil
      )
    end
  end

  private
    def transfer_has_different_accounts
      return unless inflow_transaction&.entry && outflow_transaction&.entry
      errors.add(:base, "Must be from different accounts") if to_account == from_account
    end

    def transfer_has_same_family
      return unless inflow_transaction&.entry && outflow_transaction&.entry
      errors.add(:base, "Must be from same family") unless to_account&.family == from_account&.family
    end

    def transfer_has_opposite_amounts
      return unless inflow_transaction&.entry && outflow_transaction&.entry

      inflow_entry = inflow_transaction.entry
      outflow_entry = outflow_transaction.entry

      inflow_amount = inflow_entry.amount
      outflow_amount = outflow_entry.amount

      if inflow_entry.currency == outflow_entry.currency
        # For same currency, amounts must be exactly opposite
        errors.add(:base, "Must have opposite amounts") if inflow_amount + outflow_amount != 0
      else
        # For different currencies, just check the signs are opposite
        errors.add(:base, "Must have opposite amounts") unless inflow_amount.negative? && outflow_amount.positive?
      end
    end

    def transfer_within_date_range
      return unless inflow_transaction&.entry && outflow_transaction&.entry

      date_diff = (inflow_transaction.entry.date - outflow_transaction.entry.date).abs
      max_days = status == "confirmed" ? 30 : 4
      errors.add(:base, "Must be within #{max_days} days") if date_diff > max_days
    end
end
