# frozen_string_literal: true

class AddFinancialScopeToAccounts < ActiveRecord::Migration[7.2]
  def up
    add_column :accounts, :financial_scope, :string, null: false, default: "personal"
    add_index :accounts, [ :family_id, :financial_scope ], name: "index_accounts_on_family_id_and_financial_scope"

    RlsContext.with_auth_bypass(reason: "backfill_financial_scope") do
      execute <<~SQL.squish
        UPDATE accounts
        SET financial_scope = 'business'
        WHERE accountable_type = 'OtherAsset'
          AND name = 'Mercadería'
      SQL

      execute <<~SQL.squish
        UPDATE accounts
        SET financial_scope = 'business'
        FROM credit_cards
        WHERE accounts.accountable_type = 'CreditCard'
          AND accounts.accountable_id = credit_cards.id
          AND credit_cards.usage_label_type = 'business'
      SQL
    end
  end

  def down
    remove_index :accounts, name: "index_accounts_on_family_id_and_financial_scope"
    remove_column :accounts, :financial_scope
  end
end
