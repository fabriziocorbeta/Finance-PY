# frozen_string_literal: true

class Settings::IosShortcutsController < ApplicationController
  layout "settings"

  before_action :set_ios_key, only: %i[show create destroy]

  def show
    load_show_state
  end

  def create
    @plain_ios_key = ApiKey.generate_secure_key
    new_key = Current.user.api_keys.build(
      name: params.dig(:api_key, :name).presence || "Apple Pay iOS Shortcut",
      source: "ios_shortcut",
      scopes: [ "ios_shortcut" ],
      key: @plain_ios_key
    )

    existing_keys = Current.user.api_keys.active.ios_shortcut.to_a
    existing_keys.each { |key| key.update_column(:revoked_at, Time.current) }

    if new_key.save
      flash[:plain_ios_key] = @plain_ios_key
      flash[:newly_created_ios_key] = true
      redirect_to settings_ios_shortcut_path, notice: "Clave para Atajos de iOS generada correctamente."
    else
      existing_keys.each { |key| key.update_column(:revoked_at, nil) }
      @ios_key = existing_keys.first
      @plain_ios_key = nil
      load_show_state
      flash.now[:alert] = new_key.errors.full_messages.to_sentence
      render :show, status: :unprocessable_entity
    end
  end

  def destroy
    if @ios_key.nil?
      redirect_to settings_ios_shortcut_path, alert: "No hay una clave activa de Atajos de iOS."
    elsif @ios_key.revoke!
      redirect_to settings_ios_shortcut_path, notice: "Clave de Atajos de iOS revocada."
    else
      redirect_to settings_ios_shortcut_path, alert: "No se pudo revocar la clave."
    end
  end

  def update_mappings
    writable_accounts = Current.family.accounts
      .visible
      .writable_by(Current.user)
      .includes(:accountable)
      .index_by(&:id)

    mappings_param = params[:mappings]
    if mappings_param.respond_to?(:each)
      mappings_param.each do |account_id, attrs|
        account = writable_accounts[account_id.to_s]
        next unless account

        permitted = attrs.permit(:wallet_card_name, :card_identifier)
        if permitted.key?(:card_identifier)
          account.update(card_identifier: permitted[:card_identifier].presence)
        end
        if permitted.key?(:wallet_card_name) && account.credit_card.present?
          account.credit_card.update(wallet_card_name: permitted[:wallet_card_name].presence)
        end
      end
    end

    if params.key?(:default_account_id)
      default_id = params[:default_account_id].to_s.presence
      if default_id.nil?
        Current.user.update(default_account_id: nil)
      else
        target = Current.family.accounts.visible.writable_by(Current.user).find_by(id: default_id)
        Current.user.update(default_account: target) if target
      end
    end

    redirect_to settings_ios_shortcut_path, notice: "Mapeo de tarjetas Apple Wallet actualizado."
  end

  def simulate
    sim_params = simulate_params
    persist_record = ActiveModel::Type::Boolean.new.cast(sim_params[:persist])
    processor = InboundPurchase::Processor.new(
      sim_params.except(:persist).to_h.merge(account_id: params.dig(:simulation, :account_id).presence || params[:account_id].presence),
      family: Current.family,
      user: Current.user,
      source: "apple_pay"
    )

    if persist_record
      result = processor.process
      available_money = result.account&.credit_card&.calculated_available_credit_money
      @simulation_result = {
        ok: true,
        persisted: true,
        duplicate: result.duplicate?,
        account_name: result.account.name,
        entry_id: result.entry&.id,
        amount_formatted: result.entry&.amount_money&.format,
        formatted_amount: result.entry&.amount_money&.format,
        description: result.entry&.name,
        merchant_name: result.transaction&.merchant&.name || result.entry&.name,
        category_name: result.category&.name,
        categorization_level: result.categorization_level,
        categorization_source: result.categorization_level,
        remaining_credit: available_money&.format
      }
    else
      preview = processor.preview
      formatted = begin
        Money.new(preview[:entry_amount], preview[:entry_currency]).format
      rescue StandardError
        "#{preview[:entry_currency]} #{preview[:entry_amount]}"
      end
      @simulation_result = preview.merge(
        ok: true,
        persisted: false,
        formatted_amount: formatted,
        merchant_name: preview[:description],
        categorization_source: preview[:categorization_level]
      )
    end

    respond_to do |format|
      format.json { render json: @simulation_result, status: :ok }
      format.html do
        load_show_state
        render :show
      end
    end
  rescue InboundPurchase::Processor::Error => e
    @simulation_result = { ok: false, error: e.message }
    respond_to do |format|
      format.json { render json: @simulation_result, status: :unprocessable_entity }
      format.html do
        load_show_state
        flash.now[:alert] = e.message
        render :show, status: :unprocessable_entity
      end
    end
  end

  private

    def set_ios_key
      @ios_key = Current.user.api_keys.active.ios_shortcut.first
    end

    def load_show_state
      @breadcrumbs = [
        [ t("breadcrumbs.home"), root_path ],
        [ "Apple Pay & Atajos iOS", nil ]
      ]
      @current_ios_key = @ios_key
      @plain_ios_key = flash[:plain_ios_key].presence || @ios_key&.plain_key
      @newly_created_ios_key = flash[:newly_created_ios_key].present?
      @credit_card_accounts = Current.user.accessible_accounts
        .visible
        .where(accountable_type: "CreditCard")
        .includes(:accountable)
        .alphabetically
        .to_a
      @writable_accounts = Current.family.accounts
        .visible
        .writable_by(Current.user)
        .includes(:accountable)
        .alphabetically
        .to_a
      @accounts = @writable_accounts
      @mappable_accounts = @writable_accounts
      @default_account = Current.user.default_account
      @categories = Current.family.categories.alphabetically.to_a
      @recent_apple_pay_entries = Current.family.entries
        .where(source: "apple_pay", account_id: Current.user.accessible_accounts.select(:id))
        .includes(:account, entryable: [ :category, :merchant ])
        .order(date: :desc, created_at: :desc)
        .limit(10)
      @endpoint_url = "#{request.base_url}/api/v1/ios_shortcuts/expenses"
      @metadata_url = "#{request.base_url}/api/v1/ios_shortcuts/metadata"
    end

    def simulate_params
      raw = params[:simulation].present? ? params.require(:simulation) : params
      raw.permit(
        :amount, :currency, :merchant, :item, :wallet_card_name, :card_name,
        :card_identifier, :institution_name, :category_id, :category_name,
        :installments, :ai_categorize, :persist
      )
    end
end
