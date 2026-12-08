# frozen_string_literal: true

class Api::V1::TransactionsController < Api::V1::BaseController
  include Pagy::Backend
  include ActiveStorage::Streaming

  # Ensure proper scope authorization for read vs write access
  before_action :ensure_read_scope, only: [ :index, :show, :invoice_photo ]
  before_action :ensure_write_scope, only: [ :create, :update, :destroy, :upload_invoice_photo, :delete_invoice_photo, :analyze_invoice, :parse_text ]
  before_action :set_transaction, only: [ :show, :update, :destroy, :invoice_photo, :upload_invoice_photo, :delete_invoice_photo ]

  def index
    family = current_family
    accessible_account_ids = family.accounts.accessible_by(current_resource_owner).select(:id)
    transactions_query = family.transactions.visible
      .joins(:entry).where(entries: { account_id: accessible_account_ids })

    # Apply filters
    transactions_query = apply_filters(transactions_query)

    # Apply search
    transactions_query = apply_search(transactions_query) if params[:search].present?

    # Include necessary associations for efficient queries
    transactions_query = transactions_query.with_attached_attachments.includes(
      { entry: :account },
      :category, :merchant, :tags,
      transfer_as_outflow: {
        inflow_transaction: [ { entry: :account }, :category, :merchant, :tags ],
        outflow_transaction: [ { entry: :account }, :category, :merchant, :tags ]
      },
      transfer_as_inflow: {
        inflow_transaction: [ { entry: :account }, :category, :merchant, :tags ],
        outflow_transaction: [ { entry: :account }, :category, :merchant, :tags ]
      }
    ).reverse_chronological

    # Handle pagination with Pagy
    @pagy, @transactions = pagy(
      transactions_query,
      page: safe_page_param,
      limit: safe_per_page_param
    )

    # Make per_page available to the template
    @per_page = safe_per_page_param

    # Rails will automatically use app/views/api/v1/transactions/index.json.jbuilder
    render :index

  rescue => e
    Rails.logger.error "TransactionsController#index error: #{e.message}"
    Rails.logger.error e.backtrace.join("\n")

    render json: {
      error: "internal_server_error",
      message: "An unexpected error occurred"
    }, status: :internal_server_error
  end

  def show
    # Rails will automatically use app/views/api/v1/transactions/show.json.jbuilder
    render :show

  rescue => e
    Rails.logger.error "TransactionsController#show error: #{e.message}"
    Rails.logger.error e.backtrace.join("\n")

    render json: {
      error: "internal_server_error",
      message: "An unexpected error occurred"
    }, status: :internal_server_error
  end

  def create
    family = current_family

    # Validate account_id is present
    unless transaction_params[:account_id].present?
      render json: {
        error: "validation_failed",
        message: "Account ID is required",
        errors: [ "Account ID is required" ]
      }, status: :unprocessable_entity
      return
    end

    account = family.accounts.writable_by(current_resource_owner).find(transaction_params[:account_id])
    @entry = account.entries.new(entry_params_for_create)

    if @entry.save
      apply_location_to_transaction!(@entry.transaction)
      apply_fuel_log_to_entry!(@entry)
      @entry.sync_account_later
      @entry.lock_saved_attributes!
      @entry.transaction.lock_attr!(:tag_ids) if @entry.transaction.tags.any?

      @transaction = @entry.transaction.reload
      render :show, status: :created
    else
      render json: {
        error: "validation_failed",
        message: "Transaction could not be created",
        errors: @entry.errors.full_messages
      }, status: :unprocessable_entity
    end

  rescue => e
    Rails.logger.error "TransactionsController#create error: #{e.message}"
    Rails.logger.error e.backtrace.join("\n")

    render json: {
      error: "internal_server_error",
      message: "An unexpected error occurred"
    }, status: :internal_server_error
  end

  def update
    if @entry.split_child?
      render json: { error: "validation_failed", message: "Split child transactions cannot be edited directly. Use the split editor." }, status: :unprocessable_entity
      return
    end

    if @entry.split_parent? && split_financial_fields_changed?
      render json: { error: "validation_failed", message: "Split parent amount, date, and type cannot be changed directly. Use the split editor." }, status: :unprocessable_entity
      return
    end

    Entry.transaction do
      if @entry.update(entry_params_for_update)
        # Handle tags separately - only when explicitly provided in the request
        # This allows clearing tags with tag_ids: [] while preserving tags when not specified
        if tags_provided?
          @entry.transaction.tag_ids = transaction_params[:tag_ids] || []
          @entry.transaction.save!
          @entry.transaction.lock_attr!(:tag_ids) if @entry.transaction.tags.any?
        end

        apply_location_to_transaction!(@entry.transaction)
        apply_fuel_log_to_entry!(@entry)

        @entry.sync_account_later
        @entry.lock_saved_attributes!

        @transaction = @entry.transaction.reload
        render :show
      else
        render json: {
          error: "validation_failed",
          message: "Transaction could not be updated",
          errors: @entry.errors.full_messages
        }, status: :unprocessable_entity
        raise ActiveRecord::Rollback
      end
    end

  rescue => e
    Rails.logger.error "TransactionsController#update error: #{e.message}"
    Rails.logger.error e.backtrace.join("\n")

    render json: {
      error: "internal_server_error",
      message: "An unexpected error occurred"
    }, status: :internal_server_error
  end

  def destroy
    if @entry.split_child?
      render json: { error: "validation_failed", message: "Split child transactions cannot be deleted individually." }, status: :unprocessable_entity
      return
    end

    @entry.destroy!
    @entry.sync_account_later

    render json: {
      message: "Transaction deleted successfully"
    }, status: :ok

  rescue => e
    Rails.logger.error "TransactionsController#destroy error: #{e.message}"
    Rails.logger.error e.backtrace.join("\n")

    render json: {
      error: "internal_server_error",
      message: "An unexpected error occurred"
    }, status: :internal_server_error
  end

  def invoice_photo
    if @transaction.attachments.attached?
      disposition = params[:disposition] == "attachment" ? "attachment" : "inline"
      send_blob_stream @transaction.attachments.first.blob, disposition: disposition
    else
      render json: {
        error: "not_found",
        message: "Invoice photo not found"
      }, status: :not_found
    end
  end

  def upload_invoice_photo
    unless current_family.accounts.writable_by(current_resource_owner).exists?(id: @entry.account_id)
      render json: { error: "forbidden", message: "You do not have write access to this account" }, status: :forbidden
      return
    end

    file = params[:invoice_photo] || params[:file] || params[:attachment] || params.dig(:transaction, :invoice_photo)

    if file.blank?
      render json: {
        error: "validation_failed",
        message: "Invoice photo file is required",
        errors: [ "Invoice photo file is required" ]
      }, status: :unprocessable_entity
      return
    end

    existing_ids = @transaction.attachments.pluck(:id)
    @transaction.attachments.attach(file)

    if @transaction.valid?
      @transaction.attachments.where(id: existing_ids).each(&:purge) if existing_ids.any?
      @transaction.reload
      enqueue_invoice_learning(@transaction)
      render :show, status: :ok
    else
      errors = @transaction.errors.full_messages
      @transaction.attachments.where.not(id: existing_ids).each(&:purge)
      @transaction.reload
      render json: {
        error: "validation_failed",
        message: errors.first || "Invoice photo could not be uploaded",
        errors: errors
      }, status: :unprocessable_entity
    end
  rescue => e
    Rails.logger.error "TransactionsController#upload_invoice_photo error: #{e.message}"
    Rails.logger.error e.backtrace.join("\n")

    render json: {
      error: "internal_server_error",
      message: "An unexpected error occurred"
    }, status: :internal_server_error
  end

  def delete_invoice_photo
    unless current_family.accounts.writable_by(current_resource_owner).exists?(id: @entry.account_id)
      render json: { error: "forbidden", message: "You do not have write access to this account" }, status: :forbidden
      return
    end

    @transaction.attachments.purge if @transaction.attachments.attached?
    @transaction.reload
    render :show, status: :ok
  rescue => e
    Rails.logger.error "TransactionsController#delete_invoice_photo error: #{e.message}"
    Rails.logger.error e.backtrace.join("\n")

    render json: {
      error: "internal_server_error",
      message: "An unexpected error occurred"
    }, status: :internal_server_error
  end

  def analyze_invoice
    file = params[:invoice_photo] || params[:file] || params[:attachment]

    if file.blank? || !file.respond_to?(:read)
      return render json: {
        error: "validation_failed",
        message: "Invoice photo or PDF file is required",
        errors: [ "Invoice photo or PDF file is required" ]
      }, status: :unprocessable_entity
    end

    content_type = file.content_type.to_s.downcase
    unless Transaction::ALLOWED_CONTENT_TYPES.include?(content_type)
      return render json: {
        error: "validation_failed",
        message: "Unsupported file type. Allowed: JPEG, PNG, GIF, WebP or PDF",
        errors: [ "Unsupported file type" ]
      }, status: :unprocessable_entity
    end

    if file.size > Transaction::MAX_ATTACHMENT_SIZE
      return render json: {
        error: "validation_failed",
        message: "File is too large (maximum 10MB)",
        errors: [ "File is too large" ]
      }, status: :unprocessable_entity
    end

    provider = Provider::Registry.get_provider(:openai)
    if provider.blank?
      return render json: {
        error: "provider_unavailable",
        message: "AI provider is not configured"
      }, status: :service_unavailable
    end

    if UsageQuota.llm_quota_exceeded?(current_family)
      return render json: {
        error: "llm_quota_exceeded",
        message: I18n.t("chats.errors.llm_quota_exceeded")
      }, status: :too_many_requests
    end

    filename = file.respond_to?(:original_filename) ? file.original_filename.to_s : "invoice"
    response = provider.analyze_invoice(
      content: file.read,
      content_type: content_type,
      filename: filename,
      family: current_family
    )

    unless response.success?
      return render json: {
        error: "analysis_failed",
        message: response.error&.message || "Could not analyze invoice"
      }, status: :unprocessable_entity
    end

    invoice_data = response.data
    if invoice_data[:amount].nil? && invoice_data[:merchant].blank? && invoice_data[:commercial_name].blank? && invoice_data[:legal_name].blank?
      return render json: {
        error: "analysis_failed",
        message: "No se pudieron extraer los datos de la factura. Probá sacar la foto más de cerca o reintentá."
      }, status: :unprocessable_entity
    end

    suggestion = AiTransactionSuggester.new(
      family: current_family,
      user: current_resource_owner
    ).suggest_from_invoice(invoice_data)

    render json: {
      invoice: invoice_data,
      suggestion: suggestion
    }, status: :ok
  rescue => e
    Rails.logger.error "TransactionsController#analyze_invoice error: #{e.message}"
    Rails.logger.error e.backtrace.join("\n")

    render json: {
      error: "internal_server_error",
      message: "An unexpected error occurred"
    }, status: :internal_server_error
  end

  def parse_text
    raw_text = (params[:text] || params.dig(:parse, :text)).to_s.strip

    if raw_text.blank?
      return render json: {
        error: "validation_failed",
        message: "Text is required",
        errors: [ "Text is required" ]
      }, status: :unprocessable_entity
    end

    if raw_text.length > Provider::Openai::TextTransactionsExtractor::MAX_TEXT_LENGTH
      return render json: {
        error: "validation_failed",
        message: "Text is too long (maximum #{Provider::Openai::TextTransactionsExtractor::MAX_TEXT_LENGTH} characters)",
        errors: [ "Text is too long" ]
      }, status: :unprocessable_entity
    end

    provider = Provider::Registry.get_provider(:openai)
    if provider.blank?
      return render json: {
        error: "provider_unavailable",
        message: "AI provider is not configured"
      }, status: :service_unavailable
    end

    if UsageQuota.llm_quota_exceeded?(current_family)
      return render json: {
        error: "llm_quota_exceeded",
        message: I18n.t("chats.errors.llm_quota_exceeded")
      }, status: :too_many_requests
    end

    categories = current_family.categories.alphabetically.map do |cat|
      { id: cat.id, name: cat.name }
    end

    response = provider.extract_text_transactions(
      text: raw_text,
      default_currency: current_family.currency,
      categories: categories,
      family: current_family
    )

    unless response.success?
      return render json: {
        error: "parse_failed",
        message: response.error&.message || "Could not parse transactions from text"
      }, status: :unprocessable_entity
    end

    items = AiTransactionSuggester.new(
      family: current_family,
      user: current_resource_owner
    ).suggest_from_text_items(response.data[:items])

    render json: {
      items: items,
      count: items.size
    }, status: :ok
  rescue => e
    Rails.logger.error "TransactionsController#parse_text error: #{e.message}"
    Rails.logger.error e.backtrace.join("\n")

    render json: {
      error: "internal_server_error",
      message: "An unexpected error occurred"
    }, status: :internal_server_error
  end

  private

    def set_transaction
      family = current_family
      @transaction = family.transactions
        .joins(entry: :account)
        .merge(Account.accessible_by(current_resource_owner))
        .find(params[:id])
      @entry = @transaction.entry
    rescue ActiveRecord::RecordNotFound
      render json: {
        error: "not_found",
        message: "Transaction not found"
      }, status: :not_found
    end

    def ensure_read_scope
      authorize_scope!(:read)
    end

    def ensure_write_scope
      authorize_scope!(:write)
    end

    def apply_filters(query)
      # Account filtering
      if params[:account_id].present?
        query = query.joins(:entry).where(entries: { account_id: params[:account_id] })
      end

      if params[:account_ids].present?
        account_ids = Array(params[:account_ids])
        query = query.joins(:entry).where(entries: { account_id: account_ids })
      end

      # Category filtering
      if params[:category_id].present?
        query = query.where(category_id: params[:category_id])
      end

      if params[:category_ids].present?
        category_ids = Array(params[:category_ids])
        query = query.where(category_id: category_ids)
      end

      # Merchant filtering
      if params[:merchant_id].present?
        query = query.where(merchant_id: params[:merchant_id])
      end

      if params[:merchant_ids].present?
        merchant_ids = Array(params[:merchant_ids])
        query = query.where(merchant_id: merchant_ids)
      end

      # Date range filtering
      if params[:start_date].present?
        query = query.joins(:entry).where("entries.date >= ?", Date.parse(params[:start_date]))
      end

      if params[:end_date].present?
        query = query.joins(:entry).where("entries.date <= ?", Date.parse(params[:end_date]))
      end

      # Amount filtering
      if params[:min_amount].present?
        min_amount = params[:min_amount].to_f
        query = query.joins(:entry).where("entries.amount >= ?", min_amount)
      end

      if params[:max_amount].present?
        max_amount = params[:max_amount].to_f
        query = query.joins(:entry).where("entries.amount <= ?", max_amount)
      end

      # Tag filtering
      if params[:tag_ids].present?
        tag_ids = Array(params[:tag_ids])
        query = query.joins(:tags).where(tags: { id: tag_ids })
      end

      # Transaction type filtering (income/expense)
      if params[:type].present?
        case params[:type].downcase
        when "income"
          query = query.joins(:entry).where("entries.amount < 0")
        when "expense"
          query = query.joins(:entry).where("entries.amount > 0")
        end
      end

      query
    end

    def apply_search(query)
      search_term = "%#{params[:search]}%"

      query.joins(:entry)
           .left_joins(:merchant)
           .where(
             "entries.name ILIKE ? OR entries.notes ILIKE ? OR merchants.name ILIKE ?",
             search_term, search_term, search_term
           )
    end

    def transaction_params
      params.require(:transaction).permit(
        :account_id, :date, :amount, :name, :description, :notes, :currency,
        :category_id, :merchant_id, :nature, :exchange_rate,
        tag_ids: []
      )
    end

    def location_params
      params.require(:transaction).permit(:latitude, :longitude)
    end

    def fuel_log_params
      params.require(:transaction).permit(
        fuel_log: [
          :fleet_vehicle_id, :odometer, :notes,
          fuel_log_lines_attributes: [ :fuel_type, :brand, :liters, :cost, :_destroy ]
        ]
      )[:fuel_log]
    end

    def apply_location_to_transaction!(transaction)
      lat = Float(location_params[:latitude], exception: false)
      lng = Float(location_params[:longitude], exception: false)
      return unless lat && lng && lat.between?(-90.0, 90.0) && lng.between?(-180.0, 180.0)

      extra = (transaction.extra || {}).dup
      extra["latitude"] = lat
      extra["longitude"] = lng
      transaction.update!(extra: extra)
    end

    def apply_fuel_log_to_entry!(entry)
      fl_params = fuel_log_params
      return if fl_params.blank?

      vehicle = current_family.fleet_vehicles.find_by(id: fl_params[:fleet_vehicle_id])
      return unless vehicle

      fuel_log = entry.fuel_log || vehicle.fuel_logs.new(entry: entry)
      fuel_log.assign_attributes(
        fleet_vehicle: vehicle,
        account: entry.account,
        logged_at: entry.date,
        odometer: fl_params[:odometer].presence,
        notes: fl_params[:notes].presence
      )
      if fl_params[:fuel_log_lines_attributes].present?
        fuel_log.fuel_log_lines.each(&:mark_for_destruction) if fuel_log.persisted?
        fl_params[:fuel_log_lines_attributes].each do |line_attrs|
          next if ActiveModel::Type::Boolean.new.cast(line_attrs[:_destroy])

          fuel_log.fuel_log_lines.build(line_attrs.except(:_destroy))
        end
      end
      fuel_log.save!
      entry.reload
    end

    def entry_params_for_create
      entry_params = {
        name: transaction_params[:name] || transaction_params[:description],
        date: transaction_params[:date],
        amount: calculate_signed_amount,
        currency: transaction_params[:currency] || current_family.currency,
        notes: transaction_params[:notes],
        entryable_type: "Transaction",
        entryable_attributes: {
          category_id: transaction_params[:category_id],
          merchant_id: transaction_params[:merchant_id],
          exchange_rate: transaction_params[:exchange_rate],
          tag_ids: transaction_params[:tag_ids] || []
        }
      }

      entry_params.compact
    end

    def entry_params_for_update
      entry_params = {
        name: transaction_params[:name] || transaction_params[:description],
        date: transaction_params[:date],
        notes: transaction_params[:notes],
        entryable_attributes: {
          id: @entry.entryable_id,
          category_id: transaction_params[:category_id],
          merchant_id: transaction_params[:merchant_id],
          exchange_rate: transaction_params[:exchange_rate]
          # Note: tag_ids handled separately in update action to distinguish
          # "not provided" from "explicitly set to empty"
        }.compact_blank
      }

      # Only update amount if provided
      if transaction_params[:amount].present?
        entry_params[:amount] = calculate_signed_amount
      end

      entry_params.compact
    end

    # Check if tag_ids was explicitly provided in the request.
    # This distinguishes between "user wants to update tags" vs "user didn't specify tags".
    def tags_provided?
      params[:transaction].key?(:tag_ids)
    end

    def split_financial_fields_changed?
      params.dig(:transaction, :amount).present? ||
        params.dig(:transaction, :date).present? ||
        params.dig(:transaction, :nature).present?
    end

    def calculate_signed_amount
      amount = transaction_params[:amount].to_f
      nature = transaction_params[:nature]

      case nature&.downcase
      when "income", "inflow"
        -amount.abs  # Income is negative
      when "expense", "outflow"
        amount.abs   # Expense is positive
      else
        amount       # Use as provided
      end
    end

    def safe_page_param
      page = params[:page].to_i
      page > 0 ? page : 1
    end

    def safe_per_page_param
      per_page = params[:per_page].to_i
      case per_page
      when 1..100
        per_page
      else
        25  # Default
      end
    end

    def enqueue_invoice_learning(transaction)
      return unless Provider::Registry.get_provider(:openai).present?
      return if UsageQuota.llm_quota_exceeded?(current_family)

      attachment = transaction.attachments.order(created_at: :desc).first
      return unless attachment

      ExtractMerchantFromInvoiceJob.perform_later(
        transaction.id,
        attachment.id,
        family_id: current_family.id
      )
    end
end
