# frozen_string_literal: true

require "test_helper"

class InboundPurchase::ProcessorTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @family.update!(currency: "PYG")
    @user = users(:family_admin)

    @card_account = @family.accounts.create!(
      owner: @user,
      name: "Itaú Visa",
      balance: 0,
      currency: "PYG",
      card_identifier: "4421",
      accountable: CreditCard.new(
        issuer_code: "itau_py",
        card_network: "visa",
        wallet_card_name: "Itau Visa",
        credit_limit: 10_000_000
      )
    )

    @supermarket_cat = @family.categories.create!(name: "Supermercado", color: "#10b981", lucide_icon: "shopping-bag")
    @fuel_cat = @family.categories.create!(name: "Combustible", color: "#f59e0b", lucide_icon: "fuel")
    @dining_cat = @family.categories.create!(name: "Restaurantes", color: "#ef4444", lucide_icon: "utensils")
  end

  test "parses Guarani amount strings and creates apple_pay entry" do
    result = InboundPurchase::Processor.new(
      {
        wallet_card_name: "Itau Visa",
        amount: "Gs. 35.000",
        merchant: "Comercio Genérico",
        timestamp: Time.current.iso8601
      },
      family: @family,
      user: @user,
      source: "apple_pay"
    ).process

    assert result.created?
    assert_equal 35_000.to_d, result.entry.amount
    assert_equal "PYG", result.entry.currency
    assert_equal "apple_pay", result.entry.source
    assert_equal "Comercio Genérico", result.entry.name
  end

  test "parses USD amount strings and converts to PYG when exchange rate exists" do
    ExchangeRate.create!(
      from_currency: "USD",
      to_currency: "PYG",
      rate: 7500,
      date: Date.current
    )

    result = InboundPurchase::Processor.new(
      {
        wallet_card_name: "Itau Visa",
        amount: "$12.50",
        merchant: "Amazon",
        timestamp: Date.current.iso8601
      },
      family: @family,
      user: @user,
      source: "apple_pay"
    ).process

    assert result.created?
    assert result.fx_applied
    assert_equal "USD", result.purchase_currency
    assert_equal "PYG", result.entry.currency
    assert_equal 93_750.to_d, result.entry.amount
    assert_equal "12.5", result.transaction.extra["apple_pay"]["fx"]["original_amount"]
  end

  test "5-level categorization cascade: L1 explicit, L2 normalizer, L3 history, L4 PY keywords, L5 AI" do
    # Level 1: explicit category_id or category_name
    l1 = InboundPurchase::Processor.new(
      { wallet_card_name: "Itau Visa", amount: "20000", merchant: "Desconocido 1", category_name: "Restaurantes" },
      family: @family, user: @user
    ).preview
    assert_equal "L1_explicit", l1[:categorization_level]
    assert_equal @dining_cat.id, l1[:category_id]

    # Level 2: TransactionNormalizer alias
    merchant = @family.merchants.create!(name: "Petrobras Express")
    MerchantAlias.create!(
      family: @family,
      merchant: merchant,
      default_category: @fuel_cat,
      pattern: "PETROBRAS EXPRESS",
      match_type: "contains",
      priority: 10
    )
    TransactionNormalizer.clear_cache(@family.id)

    l2 = InboundPurchase::Processor.new(
      { wallet_card_name: "Itau Visa", amount: "100000", merchant: "PETROBRAS EXPRESS Mcal Lopez" },
      family: @family, user: @user
    ).preview
    assert_equal "L2_normalizer", l2[:categorization_level]
    assert_equal @fuel_cat.id, l2[:category_id]

    # Level 3: family history
    hist_tx = Transaction.new(family: @family, category: @dining_cat)
    @card_account.entries.create!(
      date: 2.days.ago.to_date,
      amount: 80_000,
      currency: "PYG",
      name: "Pizzeria Bella Napoli",
      entryable: hist_tx
    )
    l3 = InboundPurchase::Processor.new(
      { wallet_card_name: "Itau Visa", amount: "90000", merchant: "Pizzeria Bella" },
      family: @family, user: @user
    ).preview
    assert_equal "L3_history", l3[:categorization_level]
    assert_equal @dining_cat.id, l3[:category_id]

    # Level 4: Local Paraguay keywords
    l4 = InboundPurchase::Processor.new(
      { wallet_card_name: "Itau Visa", amount: "55000", merchant: "Biggie Express Villa Morra" },
      family: @family, user: @user
    ).preview
    assert_equal "L4_keywords", l4[:categorization_level]
    assert_equal @supermarket_cat.id, l4[:category_id]

    # Level 5: Opt-in OpenAI::Client fallback
    Setting.stubs(:openai_access_token).returns("test-key")
    Setting.stubs(:openai_uri_base).returns(nil)
    Setting.stubs(:openai_model).returns("gpt-4o-mini")
    OpenAI::Client.any_instance.stubs(:chat).returns(
      { "choices" => [ { "message" => { "content" => "Supermercado" } } ] }
    )

    l5 = InboundPurchase::Processor.new(
      { wallet_card_name: "Itau Visa", amount: "75000", merchant: "Kiosco Raro XYZ", ai_categorize: true },
      family: @family, user: @user
    ).preview
    assert_equal "L5_ai", l5[:categorization_level]
    assert_equal @supermarket_cat.id, l5[:category_id]
  end

  test "automatically creates credit card installment plan when installments > 1" do
    result = InboundPurchase::Processor.new(
      {
        wallet_card_name: "Itau Visa",
        amount: "Gs. 1.800.000",
        merchant: "Nissei",
        item: "Auriculares",
        installments: 6
      },
      family: @family,
      user: @user,
      source: "apple_pay"
    ).process

    assert result.created?
    assert_not_nil result.installment_plan
    assert_equal 6, result.installment_plan["installments_count"]
    assert_equal 300_000.0, result.installment_plan["installment_amount"]
    assert_equal 1, @card_account.credit_card.reload.active_installment_plans.size
    assert_equal result.installment_plan["id"], result.transaction.reload.extra["apple_pay"]["installment_plan_id"]
  end

  test "idempotency returns duplicate on repeated external_id or identical transaction" do
    payload = {
      wallet_card_name: "Itau Visa",
      amount: "Gs. 45.000",
      merchant: "Superseis",
      timestamp: "2026-12-03T18:00:00Z"
    }

    first = InboundPurchase::Processor.new(payload, family: @family, user: @user, source: "apple_pay").process
    assert first.created?

    assert_no_difference "Entry.count" do
      second = InboundPurchase::Processor.new(payload, family: @family, user: @user, source: "apple_pay").process
      assert second.duplicate?
      assert_equal first.entry.id, second.entry.id
    end
  end
end
