class Assistant::Function::GetLoanDetails < Assistant::Function
  class << self
    def name
      "get_loan_details"
    end

    def description
      "Use this to get detailed loan information, amortization method, recalculated monthly payment, remaining principal, paid principal/interest, payment history, and push reminder settings."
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
          description: "Optional UUID of a specific Loan account"
        },
        account_name: {
          type: "string",
          description: "Optional partial or full name of the Loan account (e.g. 'Coomecipar')"
        }
      }
    )
  end

  def call(params = {})
    loans = find_loan_accounts(params)

    if loans.empty?
      return {
        loans: [],
        message: "No matching loan accounts found."
      }
    end

    {
      as_of_date: Date.current,
      loans: loans.map { |account| serialize_loan(account) }
    }
  end

  private

    def find_loan_accounts(params)
      scope = user.accessible_accounts.visible.where(accountable_type: "Loan").includes(:accountable)
      if params["account_id"].present?
        scope = scope.where(id: params["account_id"])
      elsif params["account_name"].present?
        scope = scope.where("LOWER(name) LIKE ?", "%#{params["account_name"].to_s.downcase}%")
      end
      scope.to_a
    end

    def serialize_loan(account)
      loan = account.loan
      summary = loan.recalculation

      {
        account_id: account.id,
        name: account.name,
        currency: account.currency,
        subtype: loan.subtype,
        rate_type: loan.rate_type,
        interest_rate: loan.interest_rate&.to_f,
        term_months: loan.term_months,
        amortization_method: loan.amortization_method,
        original_principal: summary.original_principal.amount.to_f,
        original_principal_formatted: summary.original_principal.format,
        remaining_principal: summary.remaining_principal.amount.to_f,
        remaining_principal_formatted: summary.remaining_principal.format,
        total_principal_paid: summary.total_principal_paid.amount.to_f,
        total_principal_paid_formatted: summary.total_principal_paid.format,
        total_interest_paid: summary.total_interest_paid.amount.to_f,
        total_interest_paid_formatted: summary.total_interest_paid.format,
        payments_count: summary.payments_count,
        remaining_months: summary.remaining_months,
        projected_remaining_months: summary.projected_remaining_months,
        months_saved: summary.months_saved,
        original_monthly_payment: loan.monthly_payment&.amount&.to_f,
        original_monthly_payment_formatted: loan.monthly_payment&.format,
        recalculated_monthly_payment: summary.recalculated_monthly_payment&.amount&.to_f,
        recalculated_monthly_payment_formatted: summary.recalculated_monthly_payment&.format,
        progress_percentage: summary.progress_percentage,
        estimated_payoff_date: summary.estimated_payoff_date&.iso8601,
        payment_due_day: loan.payment_due_day,
        next_due_date: loan.next_due_date&.iso8601,
        reminder_enabled: loan.reminder_enabled,
        reminder_days_before: loan.reminder_days_before,
        recent_payments: summary.payment_history.first(10).map do |row|
          {
            date: row.date&.iso8601,
            description: row.name,
            principal: row.principal_amount.amount.to_f,
            interest: row.interest_amount.amount.to_f,
            remaining_balance: row.remaining_balance.amount.to_f
          }
        end
      }
    end
end
