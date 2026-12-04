# frozen_string_literal: true

class Api::V1::IosShortcutsController < Api::V1::BaseController
  before_action :ensure_ios_shortcut_scope!

  # GET /api/v1/ios_shortcuts/metadata
  def metadata
    categories_version = current_family.categories.maximum(:updated_at)&.to_i || 0
    cache_key = [
      "ios_shortcuts_metadata/v1",
      current_family.id,
      current_resource_owner.id,
      current_resource_owner.default_account_id,
      current_family.accounts_cache_version,
      categories_version
    ]

    payload = Rails.cache.fetch(cache_key, expires_in: 10.minutes) do
      categories = current_family.categories.alphabetically.map do |cat|
        {
          id: cat.id,
          name: cat.name,
          color: cat.color,
          icon: cat.lucide_icon,
          parent_id: cat.parent_id
        }
      end

      accounts = current_family.accounts
        .visible
        .writable_by(current_resource_owner)
        .includes(:accountable)
        .alphabetically
        .map do |account|
          cc = account.credit_card? ? account.credit_card : nil
          {
            id: account.id,
            name: account.name,
            account_type: account.accountable_type&.underscore,
            currency: account.currency,
            institution_name: account.institution_name,
            card_identifier: account.card_identifier,
            wallet_card_name: cc&.wallet_card_name,
            issuer_code: cc&.issuer_code,
            is_default: account.id == current_resource_owner.default_account_id
          }
        end

      {
        family: {
          id: current_family.id,
          currency: current_family.currency
        },
        categories: categories,
        accounts: accounts,
        default_account_id: current_resource_owner.default_account_id
      }
    end

    render json: payload, status: :ok
  end

  # POST /api/v1/ios_shortcuts/expenses
  def expenses
    result = InboundPurchase::Processor.new(
      expense_params.to_h.merge(account_id: account_id_param),
      family: current_family,
      user: current_resource_owner,
      source: "apple_pay"
    ).process

    account = result.account
    cc = account&.credit_card? ? account.credit_card : nil
    entry = result.entry
    tx = result.transaction
    available_money = cc&.calculated_available_credit_money

    render json: {
      received: true,
      duplicate: result.duplicate?,
      entry_id: entry&.id,
      transaction_id: tx&.id,
      account: {
        id: account.id,
        name: account.name,
        currency: account.currency,
        wallet_card_name: cc&.wallet_card_name,
        available_credit: available_money&.amount&.to_f,
        available_credit_formatted: available_money&.format
      },
      amount_formatted: entry&.amount_money&.format,
      merchant: entry&.name,
      category: tx&.category ? { id: tx.category.id, name: tx.category.name } : nil,
      categorization_level: result.categorization_level,
      installment_plan_id: result.installment_plan&.dig("id"),
      notification_summary: build_notification_summary(result, available_money)
    }, status: result.duplicate? ? :ok : :created
  rescue InboundPurchase::Processor::Error => e
    Rails.logger.warn("iOS Shortcut expense error: #{e.message}")
    render json: { error: "unprocessable_entity", message: e.message }, status: :unprocessable_entity
  rescue => e
    Sentry.capture_exception(e) if defined?(Sentry)
    Rails.logger.error("iOS Shortcut expense unexpected error: #{e.class} - #{e.message}")
    render json: { error: "bad_request", message: "Invalid Apple Pay payload" }, status: :bad_request
  end

  private

    # Kept outside params.permit() to satisfy Brakeman taint analysis;
    # resolved safely via InboundPurchase::CardAccountResolver (Account.writable_by).
    def account_id_param
      (params[:account_id].presence || params.dig(:expense, :account_id).presence)&.to_s
    end

    def expense_params
      raw = params.key?(:expense) ? params.require(:expense) : params
      raw.permit(
        :amount,
        :currency,
        :merchant,
        :item,
        :wallet_card_name,
        :card_name,
        :card_identifier,
        :card_last_four,
        :institution_name,
        :default_account_id,
        :category_id,
        :category_name,
        :notes,
        :timestamp,
        :date,
        :raw_text,
        :nature,
        :latitude,
        :longitude,
        :device,
        :installments,
        :installments_count,
        :ai_categorize,
        :external_id
      )
    end

    def build_notification_summary(result, available_money)
      amount_text = result.entry&.amount_money&.format || ""
      merchant_text = result.entry&.name || "Apple Pay"
      category_text = result.category&.name ? " (#{result.category.name})" : ""
      prefix = result.duplicate? ? "Ya registrado" : "Registrado"
      base = "#{prefix}: #{merchant_text} - #{amount_text}#{category_text}"
      available_money ? "#{base} · Disponible: #{available_money.format}" : base
    end
end
