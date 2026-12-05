# frozen_string_literal: true

class AddLinkedAccountToAccounts < ActiveRecord::Migration[7.2]
  def change
    return if column_exists?(:accounts, :linked_account_id)

    add_reference :accounts, :linked_account,
                  type: :uuid,
                  null: true,
                  index: true,
                  foreign_key: { to_table: :accounts, on_delete: :nullify }
  end
end
