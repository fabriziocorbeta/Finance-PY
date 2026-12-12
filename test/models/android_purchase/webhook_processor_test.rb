require "test_helper"

class AndroidPurchase::WebhookProcessorTest < ActiveSupport::TestCase
  setup do
    @account = accounts(:depository)
    @family = @account.family
  end

  test "creates a positive-amount entry with the merchant/item as the name" do
    result = AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: 50000,
        merchant: "Google Play",
        item: "Some App Pro",
        timestamp: "2026-07-28T10:15:00-04:00",
        raw_text: "Some App Pro - Gs. 50.000"
      },
      family: @family
    ).process

    assert_equal :created, result

    entry = @account.entries.order(created_at: :desc).first
    assert_equal(50000.0, entry.amount.to_f)
    assert_equal "Google Play - Some App Pro", entry.name
    assert_equal "google_play", entry.source
    assert_equal Date.new(2026, 7, 28), entry.date
    assert_nil entry.transaction.category_id
    assert_equal "Some App Pro - Gs. 50.000", entry.transaction.extra["raw_text"]
  end

  test "forces the amount positive even if a negative number is sent" do
    AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: -50000,
        merchant: "Google Play",
        item: "Some App Pro",
        timestamp: "2026-07-28T10:15:00-04:00",
        raw_text: "x"
      },
      family: @family
    ).process

    entry = @account.entries.order(created_at: :desc).first
    assert_equal(50000.0, entry.amount.to_f)
  end

  test "is idempotent for the same amount/timestamp/merchant" do
    params = {
      account_id: @account.id,
      amount: 12000,
      merchant: "Google Play",
      item: "Coffee Widget",
      timestamp: "2026-07-28T09:00:00-04:00",
      raw_text: "x"
    }

    first_result = AndroidPurchase::WebhookProcessor.new(params, family: @family).process
    assert_equal :created, first_result

    assert_no_difference -> { Entry.count } do
      second_result = AndroidPurchase::WebhookProcessor.new(params, family: @family).process
      assert_equal :duplicate, second_result
    end
  end

  test "is idempotent on the same day even when re-sent hours later with a different capture timestamp" do
    first_params = {
      account_id: @account.id,
      amount: "150.808",
      merchant: "PETROBRAS AEROPUERTO",
      item: "DINELCO CLASICA 2744",
      timestamp: "2026-11-07T10:15:00-03:00",
      raw_text: "TRANS. APROBADA..."
    }

    repost_params = first_params.merge(
      timestamp: "2026-11-07T18:42:11-03:00",
      raw_text: ""
    )

    assert_equal :created, AndroidPurchase::WebhookProcessor.new(first_params, family: @family).process

    assert_no_difference -> { Entry.count } do
      second_result = AndroidPurchase::WebhookProcessor.new(repost_params, family: @family).process
      assert_equal :duplicate, second_result
    end
  end

  test "is idempotent across a midnight boundary when the repost's capture timestamp lands on the next calendar day" do
    # Confirmed in production: two "SUPERSEIS" entries, same account/amount/name,
    # inserted 1 second apart by a delayed PendingCaptureStore flush, but dated
    # 2026-11-04 and 2026-11-05 because the capture timestamps straddled midnight.
    first_params = {
      account_id: @account.id,
      amount: 33300,
      merchant: "SUPERSEIS - SHOP MADERO",
      item: "DINELCO CLASICA 2744",
      timestamp: "2026-11-04T23:58:00-03:00",
      raw_text: ""
    }

    repost_params = first_params.merge(timestamp: "2026-11-05T00:01:00-03:00")

    assert_equal :created, AndroidPurchase::WebhookProcessor.new(first_params, family: @family).process

    assert_no_difference -> { Entry.count } do
      second_result = AndroidPurchase::WebhookProcessor.new(repost_params, family: @family).process
      assert_equal :duplicate, second_result
    end
  end

  test "raises Error when the requesting user cannot write to the account (IDOR)" do
    restricted_user = users(:family_member)
    # credit_card is shared with family_member read_only (see
    # test/fixtures/account_shares.yml) -- visible, but not writable.
    read_only_account = accounts(:credit_card)
    assert_not Account.writable_by(restricted_user).exists?(id: read_only_account.id),
      "fixture assumption: family_member should not have write access to credit_card"

    error = assert_raises(AndroidPurchase::WebhookProcessor::Error) do
      AndroidPurchase::WebhookProcessor.new(
        {
          account_id: read_only_account.id,
          amount: 50000,
          merchant: "Google Play",
          item: "Some App Pro",
          timestamp: "2026-07-28T10:15:00-04:00",
          raw_text: "x"
        },
        family: @family,
        user: restricted_user
      ).process
    end

    assert_match(/Unknown account_id/, error.message)
  end

  test "raises Error for a missing account_id" do
    error = assert_raises(AndroidPurchase::WebhookProcessor::Error) do
      AndroidPurchase::WebhookProcessor.new(
        {
          account_id: nil,
          amount: 1000,
          merchant: "x",
          item: "x",
          timestamp: "2026-07-28T09:00:00-04:00",
          raw_text: "x"
        },
        family: @family
      ).process
    end
    assert_match(/account_id/, error.message)
  end

  test "raises Error for an unknown account_id" do
    error = assert_raises(AndroidPurchase::WebhookProcessor::Error) do
      AndroidPurchase::WebhookProcessor.new(
        {
          account_id: "00000000-0000-0000-0000-000000000000",
          amount: 1000,
          merchant: "x",
          item: "x",
          timestamp: "2026-07-28T09:00:00-04:00",
          raw_text: "x"
        },
        family: @family
      ).process
    end
    assert_match(/Unknown account_id/, error.message)
  end

  test "falls back to today's date when timestamp is unparseable" do
    AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: 1000,
        merchant: "Google Play",
        item: "x",
        timestamp: "not-a-real-timestamp",
        raw_text: "x"
      },
      family: @family
    ).process

    entry = @account.entries.order(created_at: :desc).first
    assert_equal Date.current, entry.date
  end

  test "raises Error for a missing amount instead of silently creating a zero-amount entry" do
    error = assert_raises(AndroidPurchase::WebhookProcessor::Error) do
      AndroidPurchase::WebhookProcessor.new(
        {
          account_id: @account.id,
          amount: nil,
          merchant: "x",
          item: "x",
          timestamp: "2026-07-28T09:00:00-04:00",
          raw_text: "x"
        },
        family: @family
      ).process
    end
    assert_match(/amount/, error.message)
  end

  test "raises Error for a non-numeric amount" do
    error = assert_raises(AndroidPurchase::WebhookProcessor::Error) do
      AndroidPurchase::WebhookProcessor.new(
        {
          account_id: @account.id,
          amount: "not-a-number",
          merchant: "x",
          item: "x",
          timestamp: "2026-07-28T09:00:00-04:00",
          raw_text: "x"
        },
        family: @family
      ).process
    end
    assert_match(/amount/, error.message)
  end

  test "treats a real Google Wallet PYG comma-thousands amount as whole guaranies, not a 1000x-smaller decimal" do
    # Confirmed against a real notification: "PYG112,000 con GNB GOOGLE ••6536"
    result = AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: "112,000",
        merchant: "Google Play",
        item: "Real Wallet notification format",
        timestamp: "2026-07-28T09:00:00-04:00",
        raw_text: "PYG112,000 con GNB GOOGLE ••6536"
      },
      family: @family
    ).process

    assert_equal :created, result
    entry = @account.entries.order(created_at: :desc).first
    assert_equal(112000.0, entry.amount.to_f)
  end

  test "treats a multi-group comma-thousands amount correctly" do
    result = AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: "1,250,000",
        merchant: "Google Play",
        item: "Large comma-thousands amount",
        timestamp: "2026-07-28T09:00:00-04:00",
        raw_text: "x"
      },
      family: @family
    ).process

    assert_equal :created, result
    entry = @account.entries.order(created_at: :desc).first
    assert_equal(1250000.0, entry.amount.to_f)
  end

  test "treats an unconfirmed dot-thousands string amount as whole guaranies, not a 1000x-smaller decimal" do
    result = AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: "150.000",
        merchant: "Google Play",
        item: "PYG thousands format",
        timestamp: "2026-07-28T09:00:00-04:00",
        raw_text: "x"
      },
      family: @family
    ).process

    assert_equal :created, result
    entry = @account.entries.order(created_at: :desc).first
    assert_equal(150000.0, entry.amount.to_f)
  end

  test "treats a multi-group dot-thousands string amount correctly" do
    result = AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: "1.250.000",
        merchant: "Google Play",
        item: "Large PYG amount",
        timestamp: "2026-07-28T09:00:00-04:00",
        raw_text: "x"
      },
      family: @family
    ).process

    assert_equal :created, result
    entry = @account.entries.order(created_at: :desc).first
    assert_equal(1250000.0, entry.amount.to_f)
  end

  test "still treats a plain decimal string amount as a decimal, not thousands-separated" do
    result = AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: "12.50",
        merchant: "Google Play",
        item: "USD-style decimal",
        timestamp: "2026-07-28T09:00:00-04:00",
        raw_text: "x"
      },
      family: @family
    ).process

    assert_equal :created, result
    entry = @account.entries.order(created_at: :desc).first
    assert_equal(12.5, entry.amount.to_f)
  end

  test "treats a comma-decimal string amount (LatAm format) correctly" do
    result = AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: "1.250.000,50",
        merchant: "Google Play",
        item: "Comma decimal format",
        timestamp: "2026-07-28T09:00:00-04:00",
        raw_text: "x"
      },
      family: @family
    ).process

    assert_equal :created, result
    entry = @account.entries.order(created_at: :desc).first
    assert_equal(1250000.50, entry.amount.to_f)
  end

  test "accepts a numeric amount sent as a string" do
    result = AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: "7500",
        merchant: "Google Play",
        item: "String amount",
        timestamp: "2026-07-28T09:00:00-04:00",
        raw_text: "x"
      },
      family: @family
    ).process

    assert_equal :created, result
    entry = @account.entries.order(created_at: :desc).first
    assert_equal(7500.0, entry.amount.to_f)
  end

  test "treats a duplicate that hits the DB unique index (not just the app-level validation) as idempotent" do
    params = {
      account_id: @account.id,
      amount: 33000,
      merchant: "Google Play",
      item: "Race condition test",
      timestamp: "2026-07-28T09:30:00-04:00",
      raw_text: "x"
    }

    AndroidPurchase::WebhookProcessor.new(params, family: @family).process

    # Simulate two near-simultaneous requests: the app-level uniqueness
    # validation only sees committed rows, so stub it to report "not taken"
    # (as it would for a request racing just ahead of the first one's
    # commit), forcing the actual insert to hit the DB's unique index and
    # raise ActiveRecord::RecordNotUnique instead of ActiveRecord::RecordInvalid.
    Entry.any_instance.stubs(:valid?).returns(true)

    assert_no_difference -> { Entry.count } do
      result = AndroidPurchase::WebhookProcessor.new(params, family: @family).process
      assert_equal :duplicate, result
    end
  end

  test "allows any account when family is nil/unset" do
    result = AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: 1000,
        merchant: "Google Play",
        item: "x",
        timestamp: "2026-07-28T09:00:00-04:00",
        raw_text: "x"
      },
      family: nil
    ).process

    assert_equal :created, result
  end

  test "rejects an account_id belonging to a different family than provided family, with the same message as an unknown account" do
    other_family = families(:inactive_trial)
    other_account = Account.create!(
      family: other_family, name: "Other Family Account", balance: 0, currency: "USD",
      accountable: Depository.new
    )

    error = assert_raises(AndroidPurchase::WebhookProcessor::Error) do
      AndroidPurchase::WebhookProcessor.new(
        {
          account_id: other_account.id,
          amount: 1000,
          merchant: "x",
          item: "x",
          timestamp: "2026-07-28T09:00:00-04:00",
          raw_text: "x"
        },
        family: @family
      ).process
    end
    assert_match(/Unknown account_id/, error.message)
  end

  test "allows an account_id in the provided family" do
    result = AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: 1000,
        merchant: "Google Play",
        item: "x",
        timestamp: "2026-07-28T09:00:00-04:00",
        raw_text: "x"
      },
      family: @family
    ).process

    assert_equal :created, result
  end

  test "auto-categorizes a fuel-station purchase as Combustible for a family with a fleet vehicle" do
    FleetVehicle.create!(family: @family, plate: "ABC123", brand: "Toyota", model: "Hilux")

    result = AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: "200.014",
        merchant: "PETROBRAS AEROPUERTO",
        item: "DINELCO CLASICA 2744",
        timestamp: "2026-10-09T21:25:00-04:00",
        raw_text: "x"
      },
      family: @family
    ).process

    assert_equal :created, result
    entry = @account.entries.order(created_at: :desc).first
    assert_equal "Combustible", entry.transaction.category.name
  end

  test "does not categorize a fuel-station purchase for a family with no fleet vehicles" do
    assert_not @family.fleet_vehicles.exists?

    AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: "200.014",
        merchant: "PETROBRAS AEROPUERTO",
        item: "DINELCO CLASICA 2744",
        timestamp: "2026-10-09T21:25:00-04:00",
        raw_text: "x"
      },
      family: @family
    ).process

    entry = @account.entries.order(created_at: :desc).first
    assert_nil entry.transaction.category_id
  end

  test "does not categorize a non-fuel merchant even for a family with a fleet vehicle" do
    FleetVehicle.create!(family: @family, plate: "XYZ789", brand: "Ford", model: "Ranger")

    AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: "50.000",
        merchant: "CONTIMARKET CHECKOUT",
        item: "DINELCO CLASICA 2744",
        timestamp: "2026-10-09T21:25:00-04:00",
        raw_text: "x"
      },
      family: @family
    ).process

    entry = @account.entries.order(created_at: :desc).first
    assert_nil entry.transaction.category_id
  end
  test "treats purchase as expense when nature is not provided (backward compatibility)" do
    result = AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: "150000",
        merchant: "FERIA ASUNCION S.A.",
        item: "Tarjeta GNB ••1234",
        timestamp: "2026-10-14T19:05:55-04:00",
        raw_text: "x"
      },
      family: @family
    ).process

    assert_equal :created, result
    entry = @account.entries.order(created_at: :desc).first
    assert_equal 150000.0, entry.amount.to_f
    assert_equal "expense", entry.classification
  end

  test "treats purchase as expense when nature is expense" do
    result = AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: "150000",
        merchant: "FERIA ASUNCION S.A.",
        item: "Tarjeta GNB ••1234",
        timestamp: "2026-10-14T19:05:55-04:00",
        raw_text: "x",
        nature: "expense"
      },
      family: @family
    ).process

    assert_equal :created, result
    entry = @account.entries.order(created_at: :desc).first
    assert_equal 150000.0, entry.amount.to_f
    assert_equal "expense", entry.classification
  end

  test "treats purchase as income when nature is income" do
    result = AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: "930000",
        merchant: "Pagos",
        item: "Cuenta Nro.***  -001",
        timestamp: "2026-10-14T19:05:55-04:00",
        raw_text: "x",
        nature: "income"
      },
      family: @family
    ).process

    assert_equal :created, result
    entry = @account.entries.order(created_at: :desc).first
    assert_equal -930000.0, entry.amount.to_f
    assert_equal "income", entry.classification
  end

  test "stores device-reported latitude/longitude/device in extra when present" do
    AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: 15000,
        merchant: "Super6",
        item: "MiTarjeta",
        timestamp: "2026-10-16T12:00:00-04:00",
        raw_text: "x",
        latitude: "-25.2968",
        longitude: "-57.5947",
        device: "SM-S928B"
      },
      family: @family
    ).process

    entry = @account.entries.order(created_at: :desc).first
    assert_equal(-25.2968, entry.transaction.extra["latitude"])
    assert_equal(-57.5947, entry.transaction.extra["longitude"])
    assert_equal "SM-S928B", entry.transaction.extra["device"]
  end

  test "omits location from extra when latitude/longitude/device are absent" do
    AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: 15000,
        merchant: "Super6",
        item: "MiTarjeta",
        timestamp: "2026-10-16T12:00:00-04:00",
        raw_text: "x"
      },
      family: @family
    ).process

    entry = @account.entries.order(created_at: :desc).first
    assert_not entry.transaction.extra.key?("latitude")
    assert_not entry.transaction.extra.key?("longitude")
    assert_not entry.transaction.extra.key?("device")
  end

  test "ignores an unparseable latitude/longitude without failing the webhook" do
    result = AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: 15000,
        merchant: "Super6",
        item: "MiTarjeta",
        timestamp: "2026-10-16T12:00:00-04:00",
        raw_text: "x",
        latitude: "not-a-number",
        longitude: "-57.5947",
        device: "SM-S928B"
      },
      family: @family
    ).process

    assert_equal :created, result
    entry = @account.entries.order(created_at: :desc).first
    assert_not entry.transaction.extra.key?("latitude")
    assert_not entry.transaction.extra.key?("longitude")
    assert_equal "SM-S928B", entry.transaction.extra["device"]
  end

  test "auto-matches both legs of an interbank transfer captured from bank notifications" do
    destination = Account.create!(
      family: @family,
      name: "Coomecipar LTDA",
      balance: 0,
      currency: @account.currency,
      accountable: Depository.new
    )

    outflow_result = AndroidPurchase::WebhookProcessor.new(
      {
        account_id: @account.id,
        amount: "438000",
        merchant: "Transferencia a COOPERATIVA COOMECIPAR LTDA",
        item: "Banco Continental",
        timestamp: "2026-11-30T11:18:30-03:00",
        raw_text: "Razon de comunicacion: La transferencia ha sido enviada",
        nature: "expense"
      },
      family: @family
    ).process
    assert_equal :created, outflow_result

    assert_difference -> { Transfer.count } => 1 do
      inflow_result = AndroidPurchase::WebhookProcessor.new(
        {
          account_id: destination.id,
          amount: "438000",
          merchant: "Transferencia BANCO CONTINENTAL S.A.E.C.A.",
          item: "Coomecipar LTDA",
          timestamp: "2026-11-30T11:18:43-03:00",
          raw_text: "Coomecipar informa: Ha recibido una transferencia...",
          nature: "income"
        },
        family: @family
      ).process
      assert_equal :created, inflow_result
    end

    outflow_entry = @account.entries.order(created_at: :desc).first
    inflow_entry = destination.entries.order(created_at: :desc).first
    assert_equal "funds_movement", outflow_entry.transaction.reload.kind
    assert_equal "funds_movement", inflow_entry.transaction.reload.kind
    assert_not_nil outflow_entry.transaction.transfer_as_outflow
    assert_equal outflow_entry.transaction.transfer_as_outflow, inflow_entry.transaction.transfer_as_inflow
  end

  def process_income(merchant:, item:, timestamp:)
    AndroidPurchase::WebhookProcessor.new(
      { account_id: @account.id, amount: "300000", merchant: merchant, item: item,
        timestamp: timestamp, raw_text: "x", nature: "income" },
      family: @family
    ).process
    @account.entries.order(created_at: :desc).first
  end

  test "categorizes an income whose concept is RELOJ as Venta de Mercaderías" do
    category = @family.categories.create!(name: "Venta de Mercaderías", color: "#10b981", lucide_icon: "shopping-bag")

    entry = process_income(merchant: "Transferencia ITAU - Reloj", item: "Banco Continental", timestamp: "2026-12-11T10:00:00-03:00")

    assert_equal category, entry.transaction.category
  end

  test "categorizes a GNB income with concept Pagos as Salario" do
    category = @family.categories.create!(name: "Salario", color: "#10b981", lucide_icon: "banknote")

    entry = process_income(merchant: "Pagos", item: "Banco GNB Cuenta Nro.***  -001", timestamp: "2026-12-11T15:58:08-03:00")

    assert_equal category, entry.transaction.category
  end

  test "does not apply income concept categories to expenses or when the category is missing" do
    @family.categories.create!(name: "Venta de Mercaderías", color: "#10b981", lucide_icon: "shopping-bag")
    AndroidPurchase::WebhookProcessor.new(
      { account_id: @account.id, amount: "300000", merchant: "Relojeria Centro Reloj", item: "x",
        timestamp: "2026-12-11T10:00:00-03:00", raw_text: "x" },
      family: @family
    ).process
    assert_nil @account.entries.order(created_at: :desc).first.transaction.category_id

    entry = process_income(merchant: "Pagos", item: "Banco GNB Cuenta Nro.***  -001", timestamp: "2026-12-11T15:58:08-03:00")
    assert_nil entry.transaction.category_id
  end

end
