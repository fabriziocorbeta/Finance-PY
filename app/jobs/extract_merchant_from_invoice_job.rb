class ExtractMerchantFromInvoiceJob < ApplicationJob
  queue_as :medium_priority

  def perform(transaction_id, attachment_id = nil, family_id: nil)
    resolved_family_id = family_id.presence || resolve_family_id(transaction_id)
    return if resolved_family_id.blank?

    RlsContext.with_family(resolved_family_id) do
      transaction = Transaction.find_by(id: transaction_id)
      return unless transaction

      attachment = if attachment_id.present?
        transaction.attachments.find_by(id: attachment_id)
      else
        transaction.attachments.first
      end
      return unless attachment

      MerchantNormalization::InvoiceLearner.new.learn!(
        transaction: transaction,
        attachment: attachment
      )
    end
  end

  private

    def resolve_family_id(transaction_id)
      RlsContext.with_auth_bypass(reason: "Resolve family_id for ExtractMerchantFromInvoiceJob") do
        Transaction.where(id: transaction_id).pick(:family_id)
      end
    end
end
