# frozen_string_literal: true

balance_money = account.balance_money
cash_balance_money = account.cash_balance_money

json.id account.id
json.name account.name
json.balance balance_money.format
json.balance_cents((balance_money.amount * balance_money.currency.minor_unit_conversion).round(0).to_i)
json.cash_balance cash_balance_money.format
json.cash_balance_cents((cash_balance_money.amount * cash_balance_money.currency.minor_unit_conversion).round(0).to_i)
json.currency account.currency
json.classification account.classification
json.account_type account.accountable_type&.underscore
json.subtype account.subtype
json.status account.status
json.institution_name account.institution_name
json.institution_domain account.institution_domain
json.card_identifier account.card_identifier
json.financial_scope account.financial_scope
json.linked_account_id account.linked_account_id
json.is_scheduled_savings account.scheduled_savings?
frozen_money = account.frozen_balance_money
json.frozen_balance frozen_money.format
json.frozen_balance_cents((frozen_money.amount * frozen_money.currency.minor_unit_conversion).round(0).to_i)
json.created_at account.created_at.iso8601
json.updated_at account.updated_at.iso8601

if account.credit_card? && account.credit_card.present?
  cc = account.credit_card
  cycle = cc.statement_cycle

  json.credit_card do
    json.available_credit cc.available_credit&.to_f
    json.credit_limit cc.credit_limit&.to_f
    json.calculated_available_credit cc.calculated_available_credit_money&.amount&.to_f
    json.used_credit cc.used_credit_money&.amount&.to_f
    json.utilization_percentage cc.utilization_percentage
    json.minimum_payment cc.minimum_payment&.to_f
    json.apr cc.apr&.to_f
    json.annual_fee cc.annual_fee&.to_f
    json.expiration_date cc.expiration_date&.iso8601
    json.closing_day cc.closing_day
    json.due_day cc.due_day
    json.days_until_closing cycle.days_until_closing
    json.next_due_date cycle.next_due_date&.iso8601
    json.days_until_due cycle.days_until_due
    json.issuer_code cc.issuer_code
    json.card_network cc.card_network
    json.card_theme cc.card_theme
    json.wallet_card_name cc.wallet_card_name
    json.usage_label cc.usage_label
    json.usage_label_type cc.usage_label_type
    json.show_chip cc.show_chip
    json.active_installment_plans_count cc.active_installment_plans.size
    json.installment_plans cc.active_installment_plans
    json.usage_history Array(cc.usage_history)
  end
end
