# frozen_string_literal: true

class CreditCard < ApplicationRecord
  include Accountable

  class InstallmentPlanError < StandardError; end

  class InstallmentPlanRecord < SimpleDelegator
    def id
      self["id"]
    end

    def merchant
      self["merchant"]
    end

    def merchant_name
      self["merchant"]
    end

    def description
      self["description"].presence || self["merchant"]
    end

    def total_amount
      self["total_amount"]
    end

    def currency
      self["currency"]
    end

    def installments_count
      self["installments_count"].to_i
    end

    def total_installments
      installments_count
    end

    def paid_installments
      self["paid_installments"].to_i
    end

    def current_installment
      paid_installments
    end

    def installment_amount
      self["installment_amount"]
    end

    def interest_rate
      BigDecimal((self["interest_rate"] || 0).to_s)
    rescue ArgumentError, TypeError
      0.to_d
    end

    def monthly_amount
      self["installment_amount"]
    end

    def remaining_amount
      total = BigDecimal(self["total_amount"].to_s)
      monthly = BigDecimal(self["installment_amount"].to_s)
      [ total - (monthly * paid_installments), 0.to_d ].max.to_f
    rescue ArgumentError, TypeError
      0.0
    end

    def start_date
      self["start_date"]
    end

    def status
      self["status"]
    end

    def created_at
      self["created_at"]
    end

    def updated_at
      self["updated_at"]
    end

    def to_h
      __getobj__
    end

    def as_json(options = nil)
      __getobj__.as_json(options)
    end
  end

  # See app/models/concerns/family_id_propagatable.rb: family_id is
  # populated by Account's propagate_family_id_to_accountable callback, not
  # set directly by callers (added in RLS Ola 2 / E1 Etapa B, see
  # db/migrate/20260923143220_add_family_id_to_accountable_and_trade_tables.rb).
  belongs_to :family, optional: true

  SUBTYPES = {
    "credit_card" => { short: "Credit Card", long: "Credit Card" }
  }.freeze

  USAGE_LABEL_TYPES = %w[personal business local daily installments subscriptions travel emergency store person].freeze
  INSTALLMENT_STATUSES = %w[active completed cancelled].freeze
  MAX_INSTALLMENTS = 120

  normalizes :wallet_card_name, :usage_label, with: ->(value) { value.to_s.strip.presence }
  normalizes :issuer_code, :card_network, :card_theme, :usage_label_type, with: ->(value) { value.to_s.strip.downcase.presence }

  validates :closing_day, numericality: { only_integer: true, in: 1..31 }, allow_nil: true
  validates :due_day, numericality: { only_integer: true, in: 1..31 }, allow_nil: true
  validates :credit_limit, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :issuer_code, inclusion: { in: BankCatalog.codes }, allow_blank: true
  validates :card_network, inclusion: { in: BankCatalog::NETWORKS }, allow_blank: true
  validates :card_theme, inclusion: { in: BankCatalog::THEMES }, allow_blank: true
  validates :usage_label_type, inclusion: { in: USAGE_LABEL_TYPES }, allow_blank: true

  before_save :record_usage_label_change
  after_save :sync_account_financial_scope, if: -> { saved_change_to_usage_label_type? && account.present? }

  class << self
    def color
      "#F13636"
    end

    def icon
      "credit-card"
    end

    def classification
      "liability"
    end
  end

  def available_credit_money
    return nil unless available_credit && account

    Money.new(available_credit, account.currency)
  end

  def minimum_payment_money
    return nil unless minimum_payment && account

    Money.new(minimum_payment, account.currency)
  end

  def annual_fee_money
    return nil unless annual_fee && account

    Money.new(annual_fee, account.currency)
  end

  def credit_limit_money
    return nil unless credit_limit && account

    Money.new(credit_limit, account.currency)
  end

  def used_credit_money
    return nil unless account

    used = [ account.balance.to_d, 0.to_d ].max
    Money.new(used, account.currency)
  end

  def calculated_available_credit_money
    return nil unless account

    if credit_limit.present?
      remaining = [ credit_limit.to_d - [ account.balance.to_d, 0.to_d ].max, 0.to_d ].max
      Money.new(remaining, account.currency)
    elsif available_credit.present?
      available_credit_money
    end
  end

  def utilization_percentage
    return nil unless account

    used = [ account.balance.to_d, 0.to_d ].max

    if credit_limit.present? && credit_limit.to_d.positive?
      ((used / credit_limit.to_d) * 100).round(1).to_f
    elsif available_credit.present?
      total = available_credit.to_d + used
      total.positive? ? ((used / total) * 100).round(1).to_f : 0.0
    end
  end

  def issuer_meta
    BankCatalog.meta_for(issuer_code)
  end

  def last_four
    account&.card_identifier
  end

  def card_gradient
    BankCatalog.theme_gradient(card_theme, issuer_code: issuer_code)
  end

  def statement_cycle(reference_date: Date.current)
    CreditCard::StatementCycleCalculator.new(self, reference_date: reference_date)
  end

  def installment_plans
    Array(super).map { |plan| plan.is_a?(InstallmentPlanRecord) ? plan : InstallmentPlanRecord.new(plan.stringify_keys) }
  end

  def active_installment_plans
    installment_plans.select do |plan|
      status = plan["status"].to_s
      status != "cancelled" && status != "completed" &&
        plan["paid_installments"].to_i < plan["installments_count"].to_i
    end
  end

  def find_installment_plan(plan_id)
    installment_plans.find { |plan| plan["id"] == plan_id.to_s }
  end

  def add_installment_plan!(attrs)
    normalized = build_installment_plan_payload(attrs, use_explicit_installment: attrs.stringify_keys.key?("installment_amount"))
    plans = Array(read_attribute(:installment_plans)).map(&:dup)
    plans << normalized

    update!(installment_plans: plans)
    InstallmentPlanRecord.new(normalized)
  end

  def update_installment_plan!(plan_id, attrs)
    plans = Array(read_attribute(:installment_plans)).map(&:dup)
    index = plans.index { |plan| plan["id"] == plan_id.to_s }
    raise ActiveRecord::RecordNotFound, "Installment plan not found" if index.nil?

    existing = plans[index]
    incoming = attrs.stringify_keys
    merged_attrs = existing.merge(incoming)
    recalc_needed = (incoming.key?("total_amount") || incoming.key?("installments_count") || incoming.key?("total_installments") || incoming.key?("interest_rate")) && !incoming.key?("installment_amount")
    updated = build_installment_plan_payload(
      merged_attrs,
      id: existing["id"],
      created_at: existing["created_at"],
      use_explicit_installment: !recalc_needed
    )

    plans[index] = updated
    update!(installment_plans: plans)
    InstallmentPlanRecord.new(updated)
  end

  def remove_installment_plan!(plan_id)
    plans = Array(read_attribute(:installment_plans)).map(&:dup)
    index = plans.index { |plan| plan["id"] == plan_id.to_s }
    raise ActiveRecord::RecordNotFound, "Installment plan not found" if index.nil?

    removed = plans.delete_at(index)
    update!(installment_plans: plans)
    InstallmentPlanRecord.new(removed)
  end

  private

    def record_usage_label_change
      return unless will_save_change_to_usage_label? || will_save_change_to_usage_label_type?
      return if usage_label.blank? && usage_label_in_database.blank?

      history = Array(usage_history).map(&:dup)
      now_iso = Time.current.iso8601

      if history.any? && history.last.is_a?(Hash) && history.last["ended_at"].nil?
        history[-1]["ended_at"] = now_iso
      end

      if usage_label.present?
        history << {
          "id" => SecureRandom.uuid,
          "label" => usage_label,
          "label_type" => usage_label_type.presence || "personal",
          "started_at" => now_iso,
          "changed_at" => now_iso,
          "ended_at" => nil,
          "changed_by" => Current.user&.display_name.presence || Current.user&.email
        }.compact
      end

      self.usage_history = history
    end

    def sync_account_financial_scope
      if usage_label_type == "business"
        account.update_column(:financial_scope, "business") unless account.business_scope?
      elsif usage_label_type_before_last_save == "business"
        account.update_column(:financial_scope, "personal") if account.business_scope?
      end
    end

    def build_installment_plan_payload(attrs, id: SecureRandom.uuid, created_at: Time.current.iso8601, use_explicit_installment: false)
      h = attrs.stringify_keys
      merchant = (h["merchant"].presence || h["merchant_name"].presence || h["description"].presence).to_s.strip
      raise InstallmentPlanError, "Merchant is required" if merchant.blank?

      total_amount = parse_decimal(h["total_amount"])
      raise InstallmentPlanError, "Total amount must be greater than 0" if total_amount.nil? || total_amount <= 0

      count = (h["installments_count"].presence || h["total_installments"].presence).to_i
      raise InstallmentPlanError, "Installments count must be between 1 and #{MAX_INSTALLMENTS}" unless count.between?(1, MAX_INSTALLMENTS)

      paid = h["paid_installments"].to_i
      if paid.negative? || paid > count
        raise InstallmentPlanError, "Paid installments must be between 0 and #{count}"
      end

      interest_rate = parse_decimal(h["interest_rate"]) || 0.to_d
      raise InstallmentPlanError, "Interest rate cannot be negative" if interest_rate.negative?

      currency = (h["currency"].presence || account&.currency || "PYG").to_s.strip.upcase
      precision = currency == "PYG" ? 0 : 2

      explicit_installment = parse_decimal(h["installment_amount"])
      installment_amount = if use_explicit_installment && explicit_installment&.positive?
        explicit_installment
      elsif interest_rate.positive?
        monthly_rate = (interest_rate / 100.to_d) / 12.to_d
        factor = (1.to_d + monthly_rate)**count
        (total_amount * (monthly_rate * factor) / (factor - 1.to_d)).round(precision)
      else
        (total_amount / count).round(precision)
      end

      start_date = parse_plan_date(h["start_date"])
      status = h["status"].to_s.presence || "active"
      raise InstallmentPlanError, "Invalid installment plan status" unless INSTALLMENT_STATUSES.include?(status)

      status = "completed" if status != "cancelled" && paid >= count

      {
        "id" => id,
        "merchant" => merchant,
        "description" => h["description"].to_s.strip.presence,
        "total_amount" => total_amount.round(precision).to_f,
        "currency" => currency,
        "installments_count" => count,
        "paid_installments" => paid,
        "installment_amount" => installment_amount.round(precision).to_f,
        "interest_rate" => interest_rate.round(2).to_f,
        "start_date" => start_date.iso8601,
        "status" => status,
        "created_at" => created_at,
        "updated_at" => Time.current.iso8601
      }.compact
    end

    def parse_decimal(value)
      return nil if value.blank?

      BigDecimal(value.to_s)
    rescue ArgumentError, TypeError
      nil
    end

    def parse_plan_date(value)
      return Date.current if value.blank?
      return value.to_date if value.respond_to?(:to_date)

      Date.parse(value.to_s)
    rescue ArgumentError, TypeError
      raise InstallmentPlanError, "Invalid start_date"
    end
end
