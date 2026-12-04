# frozen_string_literal: true

class Api::V1::CreditCardInstallmentPlansController < Api::V1::BaseController
  before_action :ensure_read_scope, only: %i[index]
  before_action :ensure_write_scope, only: %i[create update destroy]
  before_action :set_credit_card_account

  def index
    include_completed = ActiveModel::Type::Boolean.new.cast(params[:include_completed])
    plans = include_completed ? Array(@credit_card.installment_plans) : @credit_card.active_installment_plans
    horizon = params[:months].present? ? params[:months].to_i : CreditCard::InstallmentProjector::DEFAULT_MONTHS
    projection = CreditCard::InstallmentProjector.for_card(@credit_card, months: horizon)

    render json: {
      data: plans,
      projection: {
        horizon_months: projection[:horizon_months],
        active_plans_count: projection[:active_plans_count],
        totals_by_currency: projection[:totals_by_currency].transform_values(&:to_f),
        months: projection[:months].map do |m|
          {
            month: m[:month],
            totals_by_currency: m[:totals_by_currency].transform_values(&:to_f),
            items_count: m[:items].size
          }
        end
      }
    }, status: :ok
  end

  def create
    plan = @credit_card.add_installment_plan!(installment_plan_params.to_h)
    render json: { data: plan }, status: :created
  rescue CreditCard::InstallmentPlanError, ArgumentError, ActiveRecord::RecordInvalid => e
    render json: {
      error: "validation_failed",
      message: e.message,
      errors: [ e.message ]
    }, status: :unprocessable_entity
  rescue ActionController::ParameterMissing => e
    render json: {
      error: "bad_request",
      message: e.message
    }, status: :bad_request
  end

  def update
    plan = @credit_card.update_installment_plan!(params[:id], installment_plan_params.to_h)
    render json: { data: plan }, status: :ok
  rescue ActiveRecord::RecordNotFound
    render json: {
      error: "not_found",
      message: "Installment plan not found"
    }, status: :not_found
  rescue CreditCard::InstallmentPlanError, ArgumentError, ActiveRecord::RecordInvalid => e
    render json: {
      error: "validation_failed",
      message: e.message,
      errors: [ e.message ]
    }, status: :unprocessable_entity
  rescue ActionController::ParameterMissing => e
    render json: {
      error: "bad_request",
      message: e.message
    }, status: :bad_request
  end

  def destroy
    @credit_card.remove_installment_plan!(params[:id])
    render json: { message: "Installment plan deleted successfully" }, status: :ok
  rescue ActiveRecord::RecordNotFound
    render json: {
      error: "not_found",
      message: "Installment plan not found"
    }, status: :not_found
  end

  private

    def ensure_read_scope
      authorize_scope!(:read)
    end

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def set_credit_card_account
      account_id = params[:account_id].to_s
      unless valid_uuid?(account_id)
        return render json: { error: "not_found", message: "Credit card account not found" }, status: :not_found
      end

      scope = if action_name == "index"
        current_family.accounts.accessible_by(current_resource_owner)
      else
        current_family.accounts.writable_by(current_resource_owner)
      end

      @account = scope.where(accountable_type: "CreditCard").includes(:accountable).find(account_id)
      @credit_card = @account.credit_card
    rescue ActiveRecord::RecordNotFound
      render json: {
        error: "not_found",
        message: "Credit card account not found"
      }, status: :not_found
    end

    def installment_plan_params
      raw = params.key?(:installment_plan) ? params.require(:installment_plan) : params
      permitted = raw.permit(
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
      if permitted[:total_installments].present? && permitted[:installments_count].blank?
        permitted[:installments_count] = permitted.delete(:total_installments)
      end
      permitted
    end
end
