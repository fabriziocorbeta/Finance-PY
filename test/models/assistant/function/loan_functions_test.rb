require "test_helper"

class Assistant::Function::LoanFunctionsTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @loan_account = accounts(:loan)
  end

  test "get_loan_details returns loan summary for user" do
    result = Assistant::Function::GetLoanDetails.new(@user).call(account_id: @loan_account.id)

    assert_equal 1, result[:loans].size
    loan_data = result[:loans].first
    assert_equal @loan_account.id, loan_data[:account_id]
    assert_equal @loan_account.name, loan_data[:name]
    assert loan_data.key?(:remaining_principal)
    assert loan_data.key?(:progress_percentage)
  end

  test "recalculate_loan recalculates and returns updated summary" do
    result = Assistant::Function::RecalculateLoan.new(@user).call(account_id: @loan_account.id)

    assert result[:success]
    assert_equal @loan_account.id, result[:account_id]
    assert result.key?(:remaining_principal_formatted)
  end

  test "configure_loan_reminder updates due day and reminder settings" do
    result = Assistant::Function::ConfigureLoanReminder.new(@user).call(
      account_id: @loan_account.id,
      payment_due_day: 20,
      reminder_days_before: 3,
      reminder_enabled: true
    )

    assert result[:success]
    assert_equal 20, result[:payment_due_day]
    assert_equal 3, result[:reminder_days_before]
    assert_equal true, result[:reminder_enabled]
    assert result[:next_due_date].present?
  end
end
