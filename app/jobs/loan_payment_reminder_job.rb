class LoanPaymentReminderJob < ApplicationJob
  queue_as :scheduled

  def perform(reference_date = Date.current)
    RlsContext.with_auth_bypass(reason: "loan_payment_reminders") do
      Loan.includes(:account).where(reminder_enabled: true).where.not(payment_due_day: nil).find_each do |loan|
        next unless loan.account&.active?
        next unless loan.reminder_due_today?(reference_date)

        payload = loan.reminder_payload(reference_date)
        subscriptions = PushSubscription.where(family_id: loan.account.family_id)

        subscriptions.find_each do |sub|
          sub.deliver!(
            title: payload[:title],
            body: payload[:body],
            url: payload[:url],
            tag: payload[:tag]
          )
        end

        loan.update_column(:last_reminder_sent_on, reference_date)
      end
    end
  end
end
