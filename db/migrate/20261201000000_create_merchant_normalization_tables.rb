class CreateMerchantNormalizationTables < ActiveRecord::Migration[7.2]
  def change
    add_column :merchants, :legal_name, :string
    add_column :merchants, :commercial_name, :string
    add_column :merchants, :tax_id, :string
    add_column :merchants, :metadata, :jsonb, null: false, default: {}

    add_index :merchants, :tax_id, where: "tax_id IS NOT NULL"

    create_table :merchant_catalog_items, id: :uuid do |t|
      t.references :family, null: true, foreign_key: true, type: :uuid
      t.references :merchant, null: false, foreign_key: true, type: :uuid
      t.string :commercial_item_name, null: false
      t.string :unit_of_measure, null: false, default: "unit"
      t.decimal :reference_unit_price, precision: 19, scale: 4
      t.decimal :price_tolerance_pct, precision: 5, scale: 2, null: false, default: 5.0
      t.string :currency, null: false, default: "PYG"
      t.date :effective_from
      t.boolean :active, null: false, default: true
      t.jsonb :metadata, null: false, default: {}

      t.timestamps
    end

    add_index :merchant_catalog_items, [ :merchant_id, :active ]
    add_index :merchant_catalog_items, [ :family_id, :merchant_id ]

    create_table :merchant_aliases, id: :uuid do |t|
      t.references :family, null: true, foreign_key: true, type: :uuid
      t.references :merchant, null: false, foreign_key: true, type: :uuid
      t.references :default_category, null: true, foreign_key: { to_table: :categories }, type: :uuid
      t.references :default_catalog_item, null: true, foreign_key: { to_table: :merchant_catalog_items }, type: :uuid
      t.string :pattern, null: false
      t.string :normalized_pattern, null: false
      t.string :match_type, null: false, default: "contains"
      t.integer :priority, null: false, default: 100
      t.boolean :active, null: false, default: true

      t.timestamps
    end

    add_index :merchant_aliases,
              [ :family_id, :normalized_pattern, :match_type ],
              unique: true,
              where: "family_id IS NOT NULL",
              name: "idx_merchant_aliases_family_pattern_unique"

    add_index :merchant_aliases,
              [ :normalized_pattern, :match_type ],
              unique: true,
              where: "family_id IS NULL",
              name: "idx_merchant_aliases_global_pattern_unique"

    add_index :merchant_aliases, [ :active, :priority ]
  end
end
