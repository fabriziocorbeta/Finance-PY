class AddPushRemindersToLoansAndCreatePushSubscriptions < ActiveRecord::Migration[7.2]
  def change
    add_column :loans, :payment_due_day, :integer
    add_column :loans, :reminder_days_before, :integer, null: false, default: 3
    add_column :loans, :reminder_enabled, :boolean, null: false, default: false
    add_column :loans, :last_reminder_sent_on, :date

    create_table :push_subscriptions, id: :uuid do |t|
      t.references :family, null: false, foreign_key: true, type: :uuid
      t.references :user, null: false, foreign_key: true, type: :uuid
      t.text :endpoint, null: false
      t.string :p256dh, null: false
      t.string :auth, null: false
      t.string :user_agent
      t.datetime :last_notified_at

      t.timestamps
    end

    add_index :push_subscriptions, [ :user_id, :endpoint ], unique: true

    reversible do |dir|
      dir.up do
        execute <<~SQL
          ALTER TABLE public.push_subscriptions ENABLE ROW LEVEL SECURITY;
          ALTER TABLE public.push_subscriptions FORCE ROW LEVEL SECURITY;
          CREATE POLICY push_subscriptions_family_isolation_policy ON public.push_subscriptions
            USING (((family_id = public.current_family_id()) OR (current_setting('app.rls_auth_bypass'::text, true) = 'true'::text)))
            WITH CHECK (((family_id = public.current_family_id()) OR (current_setting('app.rls_auth_bypass'::text, true) = 'true'::text)));
        SQL
      end

      dir.down do
        execute <<~SQL
          DROP POLICY IF EXISTS push_subscriptions_family_isolation_policy ON public.push_subscriptions;
        SQL
      end
    end
  end
end
