class Assistant::Function::RecalculateLoan < Assistant::Function
  class << self
    def name
      "recalculate_loan"
    end

    def write?
      true
    end

    def description
      "Recalculates a Loan account based on its recorded payments/statements (matching any transfers and updating remaining principal, recalculated monthly payment, and remaining term)."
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
          description: "UUID of the Loan account to recalculate"
        },
        account_name: {
          type: "string",
          description: "Partial or full name of the Loan account (e.g. 'Coomecipar')"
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
        message: "Please specify which loan account to recalculate.",
        available_loans: loan_accounts.map { |a| { id: a.id, name: a.name } }
      }
    end

    account.family.auto_match_transfers!
    summary = account.loan.recalculate!

    {
      success: true,
      account_id: account.id,
      account_name: account.name,
      original_principal_formatted: summary.original_principal.format,
      remaining_principal_formatted: summary.remaining_principal.format,
      total_principal_paid_formatted: summary.total_principal_paid.format,
      total_interest_paid_formatted: summary.total_interest_paid.format,
      payments_count: summary.payments_count,
      remaining_months: summary.remaining_months,
      projected_remaining_months: summary.projected_remaining_months,
      recalculated_monthly_payment_formatted: summary.recalculated_monthly_payment&.format,
      progress_percentage: summary.progress_percentage,
      estimated_payoff_date: summary.estimated_payoff_date&.iso8601
    }
  end
end
