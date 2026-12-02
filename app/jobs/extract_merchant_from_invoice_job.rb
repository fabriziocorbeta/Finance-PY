class ExtractMerchantFromInvoiceJob < ApplicationJob
  queue_as :medium_priority

  def perform(transaction_id, attachment_id = nil)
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
