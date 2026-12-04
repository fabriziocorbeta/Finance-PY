# frozen_string_literal: true

class CreditCardInstallmentPlansController < ApplicationController
  before_action :set_credit_card_account

  def create
    @plan = @credit_card.add_installment_plan!(installment_plan_params.to_h)

    respond_to do |format|
      format.html { redirect_to redirect_target, notice: "Compra en cuotas registrada." }
      format.turbo_stream { redirect_to redirect_target, notice: "Compra en cuotas registrada." }
      format.json { render json: { data: @plan }, status: :created }
    end
  rescue CreditCard::InstallmentPlanError, ArgumentError, ActiveRecord::RecordInvalid => e
    respond_to do |format|
      format.html { redirect_to redirect_target, alert: e.message }
      format.turbo_stream { redirect_to redirect_target, alert: e.message }
      format.json { render json: { error: e.message }, status: :unprocessable_entity }
    end
  end

  def update
    @plan = @credit_card.update_installment_plan!(params[:id], installment_plan_params.to_h)

    respond_to do |format|
      format.html { redirect_to redirect_target, notice: "Plan de cuotas actualizado." }
      format.turbo_stream { redirect_to redirect_target, notice: "Plan de cuotas actualizado." }
      format.json { render json: { data: @plan }, status: :ok }
    end
  rescue ActiveRecord::RecordNotFound
    respond_to do |format|
      format.html { redirect_to redirect_target, alert: "Plan de cuotas no encontrado." }
      format.json { render json: { error: "Plan de cuotas no encontrado" }, status: :not_found }
    end
  rescue CreditCard::InstallmentPlanError, ArgumentError, ActiveRecord::RecordInvalid => e
    respond_to do |format|
      format.html { redirect_to redirect_target, alert: e.message }
      format.turbo_stream { redirect_to redirect_target, alert: e.message }
      format.json { render json: { error: e.message }, status: :unprocessable_entity }
    end
  end

  def destroy
    @credit_card.remove_installment_plan!(params[:id])

    respond_to do |format|
      format.html { redirect_to redirect_target, notice: "Plan de cuotas eliminado." }
      format.turbo_stream { redirect_to redirect_target, notice: "Plan de cuotas eliminado." }
      format.json { render json: { message: "Plan de cuotas eliminado" }, status: :ok }
    end
  rescue ActiveRecord::RecordNotFound
    respond_to do |format|
      format.html { redirect_to redirect_target, alert: "Plan de cuotas no encontrado." }
      format.json { render json: { error: "Plan de cuotas no encontrado" }, status: :not_found }
    end
  end

  private

    def set_credit_card_account
      scope = Current.user.accessible_accounts.where(accountable_type: "CreditCard").includes(:accountable)
      @account = scope.find_by(id: params[:credit_card_id]) || scope.find_by!(accountable_id: params[:credit_card_id])
      return unless require_account_permission!(@account)

      @credit_card = @account.credit_card
    end

    def redirect_target
      params[:return_to].presence || credit_cards_path
    end

    def installment_plan_params
      raw = params[:installment_plan].present? ? params.require(:installment_plan) : params
      raw.permit(
        :merchant,
        :merchant_name,
        :description,
        :total_amount,
        :currency,
        :installments_count,
        :total_installments,
        :paid_installments,
        :installment_amount,
        :interest_rate,
        :start_date,
        :status
      )
    end
end
