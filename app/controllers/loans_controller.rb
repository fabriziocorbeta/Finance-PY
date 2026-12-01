class LoansController < ApplicationController
  include AccountableResource

  before_action :set_manageable_account, only: %i[edit update recalculate test_reminder]

  permitted_accountable_attributes(
    :id, :subtype, :rate_type, :interest_rate, :term_months, :initial_balance,
    :amortization_method, :payment_due_day, :reminder_days_before, :reminder_enabled
  )

  def recalculate
    @account.family.auto_match_transfers!
    summary = @account.loan.recalculate!

    redirect_to account_path(@account),
      notice: t(
        "loans.recalculate.success",
        count: summary.payments_count,
        balance: helpers.format_money(summary.remaining_principal)
      )
  end

  def test_reminder
    loan = @account.loan
    unless loan.payment_due_day.present?
      redirect_to account_path(@account), alert: t("loans.test_reminder.missing_due_day", default: "Configura el día de vencimiento del préstamo primero.")
      return
    end

    subscriptions = PushSubscription.where(family_id: @account.family_id)
    if subscriptions.empty?
      redirect_to account_path(@account), alert: t("loans.test_reminder.no_subscriptions", default: "Activa las notificaciones push en este navegador primero.")
      return
    end

    payload = loan.reminder_payload
    delivered = subscriptions.count do |sub|
      sub.deliver!(title: payload[:title], body: payload[:body], url: payload[:url], tag: "test-#{payload[:tag]}")
    end

    redirect_to account_path(@account), notice: t("loans.test_reminder.success", count: delivered, default: "Recordatorio push enviado a #{delivered} dispositivo(s).")
  end
end
