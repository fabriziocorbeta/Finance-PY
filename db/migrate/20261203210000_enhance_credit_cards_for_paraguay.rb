# frozen_string_literal: true

class EnhanceCreditCardsForParaguay < ActiveRecord::Migration[7.2]
  def up
    change_column :credit_cards, :available_credit, :decimal, precision: 19, scale: 4
    change_column :credit_cards, :minimum_payment, :decimal, precision: 19, scale: 4
    change_column :credit_cards, :annual_fee, :decimal, precision: 19, scale: 4

    add_column :credit_cards, :credit_limit, :decimal, precision: 19, scale: 4
    add_column :credit_cards, :closing_day, :integer
    add_column :credit_cards, :due_day, :integer
    add_column :credit_cards, :issuer_code, :string
    add_column :credit_cards, :card_network, :string
    add_column :credit_cards, :card_theme, :string
    add_column :credit_cards, :wallet_card_name, :string
    add_column :credit_cards, :usage_label, :string
    add_column :credit_cards, :usage_label_type, :string, default: "personal"
    add_column :credit_cards, :show_chip, :boolean, null: false, default: true
    add_column :credit_cards, :installment_plans, :jsonb, null: false, default: []
    add_column :credit_cards, :usage_history, :jsonb, null: false, default: []

    add_index :credit_cards,
              [ :family_id, :wallet_card_name ],
              where: "wallet_card_name IS NOT NULL",
              name: "index_credit_cards_on_family_id_and_wallet_card_name"
  end

  def down
    remove_index :credit_cards, name: "index_credit_cards_on_family_id_and_wallet_card_name"

    remove_column :credit_cards, :usage_history
    remove_column :credit_cards, :installment_plans
    remove_column :credit_cards, :show_chip
    remove_column :credit_cards, :usage_label_type
    remove_column :credit_cards, :usage_label
    remove_column :credit_cards, :wallet_card_name
    remove_column :credit_cards, :card_theme
    remove_column :credit_cards, :card_network
    remove_column :credit_cards, :issuer_code
    remove_column :credit_cards, :due_day
    remove_column :credit_cards, :closing_day
    remove_column :credit_cards, :credit_limit

    change_column :credit_cards, :annual_fee, :decimal, precision: 10, scale: 2
    change_column :credit_cards, :minimum_payment, :decimal, precision: 10, scale: 2
    change_column :credit_cards, :available_credit, :decimal, precision: 10, scale: 2
  end
end
