class Assistant::Function::ConfigureLoanReminder < Assistant::Function
  class << self
    def name
      "configure_loan_reminder"
    end

    def write?
      true
    end

    def description
      "Configures push payment reminders for a Loan account (monthly due day, days before due date to remind, and enabled flag)."
    end
  end

  def strict_mode?
    false
  end

  def params_schema
    build_schema(
      properties: {
        account_id: {
          type: "string",
          description: "UUID of the Loan account"
        },
        account_name: {
          type: "string",
          description: "Partial or full name of the Loan account (e.g. 'Coomecipar')"
        },
        payment_due_day: {
          type: "integer",
          description: "Day of month when the loan installment is due (1-31)"
        },
        reminder_days_before: {
          type: "integer",
          description: "How many days before the due date to send the push reminder (0-30)"
        },
        reminder_enabled: {
          type: "boolean",
          description: "Whether push reminders are enabled for this loan"
        }
      }
    )
  end

  def call(params = {})
    loan_accounts = user.accessible_accounts.writable_by(user).visible.where(accountable_type: "Loan").includes(:accountable).to_a

    account = if params["account_id"].present?
      loan_accounts.find { |a| a.id == params["account_id"] }
    elsif params["account_name"].present?
      q = params["account_name"].to_s.downcase
      loan_accounts.find { |a| a.name.downcase.include?(q) }
    elsif loan_accounts.size == 1
      loan_accounts.first
    end

    unless account
      return {
        success: false,
        error: "loan_not_found",
        message: "Please specify which loan account to configure.",
        available_loans: loan_accounts.map { |a| { id: a.id, name: a.name } }
      }
    end

    loan = account.loan
    attrs = {}
    attrs[:payment_due_day] = params["payment_due_day"].to_i if params.key?("payment_due_day")
    attrs[:reminder_days_before] = params["reminder_days_before"].to_i if params.key?("reminder_days_before")
    attrs[:reminder_enabled] = ActiveModel::Type::Boolean.new.cast(params["reminder_enabled"]) if params.key?("reminder_enabled")

    if loan.update(attrs)
      {
        success: true,
        account_id: account.id,
        account_name: account.name,
        payment_due_day: loan.payment_due_day,
        reminder_days_before: loan.reminder_days_before,
        reminder_enabled: loan.reminder_enabled,
        next_due_date: loan.next_due_date&.iso8601
      }
    else
      {
        success: false,
        errors: loan.errors.full_messages
      }
    end
  end
end
