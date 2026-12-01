# frozen_string_literal: true

class Api::V1::LoanRemindersController < Api::V1::BaseController
  def index
    loans = Current.family.accounts
      .active
      .where(accountable_type: "Loan")
      .includes(:accountable)
      .filter_map do |account|
        loan = account.loan
        next unless loan&.reminder_due_soon?

        payload = loan.reminder_payload
        {
          loan_id: loan.id,
          account_id: account.id,
          account_name: account.name,
          title: payload[:title],
          body: payload[:body],
          due_date: payload[:due_date],
          days_until_due: payload[:days_until_due],
          tag: payload[:tag],
          remaining_principal: loan.recalculation.remaining_principal.amount.to_f,
          currency: account.currency
        }
      end

    render json: { reminders: loans }
  end
end
