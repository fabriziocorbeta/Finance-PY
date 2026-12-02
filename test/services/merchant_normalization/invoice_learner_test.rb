require "test_helper"

module MerchantNormalization
  class InvoiceLearnerTest < ActiveSupport::TestCase
    setup do
      @family = families(:dylan_family)
      @account = accounts(:depository)
      @category = @family.categories.create!(name: "Combustible")
    end

    test "learns merchant, tax_id, catalog items, alias and backfills pending transactions" do
      tx1 = Transaction.create!(family: @family, category: @category)
      Entry.create!(
        account: @account,
        date: Date.new(2026, 11, 13),
        name: "ENERGY 4TO BARRIO - DINELCO CLASICA 2744",
        amount: -327_584,
        currency: "PYG",
        entryable: tx1
      )

      pending_tx = Transaction.create!(
        family: @family,
        extra: {
          "normalization" => {
            "status" => "unmatched",
            "needs_review" => true,
            "raw_description" => "ENERGY 4TO BARRIO - Amex Gold ••2269",
            "normalized_description" => "energy 4to barrio amex gold 2269"
          }
        }
      )
      Entry.create!(
        account: @account,
        date: Date.new(2026, 11, 20),
        name: "ENERGY 4TO BARRIO - Amex Gold ••2269",
        amount: -150_000,
        currency: "PYG",
        entryable: pending_tx
      )

      invoice_data = {
        merchant: "ENERGY 4TO BARRIO LUQUE",
        legal_name: "GRUPO CRISMA S.A.",
        commercial_name: "ENERGY 4TO BARRIO LUQUE",
        tax_id: "80052556-6",
        date: "2026-11-13",
        amount: 327_584.0,
        currency: "PYG",
        invoice_number: "001-001-0001234",
        line_items: [
          { description: "ALCOHOL ENERGY", quantity: 51.62, unit_price: 4990.0, total: 257_584.0 },
          { description: "SUPER 97 ENERGY", quantity: 8.05, unit_price: 8690.0, total: 70_000.0 }
        ]
      }

      result = InvoiceLearner.new.learn!(transaction: tx1, invoice_data: invoice_data)

      assert_not_nil result
      assert_equal "80052556-6", result.merchant.tax_id
      assert_equal "GRUPO CRISMA S.A.", result.merchant.legal_name
      assert_equal "ENERGY 4TO BARRIO", result.merchant_alias.pattern
      assert_equal 2, result.catalog_items.size
      assert_equal "liter", result.catalog_items.first.unit_of_measure
      assert_equal 1, result.backfilled_count

      tx1.reload
      assert_equal result.merchant.id, tx1.merchant_id
      assert_equal "invoice_extraction", tx1.normalization_metadata["pipeline_stage"]

      pending_tx.reload
      assert_equal result.merchant.id, pending_tx.merchant_id
      assert_equal "matched", pending_tx.normalization_metadata["status"]
    end

    test "derive_pattern strips card and bank suffixes" do
      assert_equal "ENERGY 4TO BARRIO", InvoiceLearner.derive_pattern("ENERGY 4TO BARRIO - DINELCO CLASICA 2744")
      assert_equal "ESTACION BAHIA S.A.", InvoiceLearner.derive_pattern("ESTACION BAHIA S.A. - Amex Gold ••2269")
      assert_equal "LA VIENESA-PLAZA MADER", InvoiceLearner.derive_pattern("LA VIENESA-PLAZA MADER - GNB GOOGLE ••6536")
    end

    test "ExtractMerchantFromInvoiceJob resolves family RLS even without family_id arg" do
      tx = Transaction.create!(family: @family, category: @category)
      Entry.create!(
        account: @account,
        date: Date.new(2026, 11, 20),
        name: "GRIMMS - Amex Gold ••2269",
        amount: -61_000,
        currency: "PYG",
        entryable: tx
      )

      RlsContext.reset
      assert_nothing_raised do
        ExtractMerchantFromInvoiceJob.perform_now(tx.id)
      end
    end
  end
end
