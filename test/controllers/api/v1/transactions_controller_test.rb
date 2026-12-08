# frozen_string_literal: true

require "test_helper"

class Api::V1::TransactionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    @family = @user.family
    @account = @family.accounts.first
    @transaction = @family.transactions.first

    # Destroy existing active API keys to avoid validation errors
    @user.api_keys.active.destroy_all

    # Create fresh API keys instead of using fixtures to avoid parallel test conflicts (rate limiting in test)
    @api_key = ApiKey.create!(
      user: @user,
      name: "Test Read-Write Key",
      scopes: [ "read_write" ],
      display_key: "test_rw_#{SecureRandom.hex(8)}"
    )

    @read_only_api_key = ApiKey.create!(
      user: @user,
      name: "Test Read-Only Key",
      scopes: [ "read" ],
      display_key: "test_ro_#{SecureRandom.hex(8)}",
      source: "mobile"  # Use different source to allow multiple keys
    )

    # Clear any existing rate limit data
    Redis.new.del("api_rate_limit:#{@api_key.id}")
    Redis.new.del("api_rate_limit:#{@read_only_api_key.id}")
  end

  # INDEX action tests
  test "should get index with valid API key" do
    get api_v1_transactions_url, headers: api_headers(@api_key)
    assert_response :success

    response_data = JSON.parse(response.body)
    assert response_data.key?("transactions")
    assert response_data.key?("pagination")

    # Agent-friendly numeric fields (validate type + sign invariants)
    first = response_data["transactions"].first
    assert_amount_cents_fields(first)
    assert response_data["pagination"].key?("page")
    assert response_data["pagination"].key?("per_page")
    assert response_data["pagination"].key?("total_count")
    assert response_data["pagination"].key?("total_pages")
  end

  test "should get index with read-only API key" do
    get api_v1_transactions_url, headers: api_headers(@read_only_api_key)
    assert_response :success
  end

  test "should filter transactions by account_id" do
    get api_v1_transactions_url, params: { account_id: @account.id }, headers: api_headers(@api_key)
    assert_response :success

    response_data = JSON.parse(response.body)
    response_data["transactions"].each do |transaction|
      assert_equal @account.id, transaction["account"]["id"]
    end
  end

  test "should filter transactions by date range" do
    start_date = 1.month.ago.to_date
    end_date = Date.current

    get api_v1_transactions_url,
        params: { start_date: start_date, end_date: end_date },
        headers: api_headers(@api_key)
    assert_response :success

    response_data = JSON.parse(response.body)
    response_data["transactions"].each do |transaction|
      transaction_date = Date.parse(transaction["date"])
      assert transaction_date >= start_date
      assert transaction_date <= end_date
    end
  end

  test "should search transactions" do
    # Create a transaction with a specific name for testing
    entry = @account.entries.create!(
      name: "Test Coffee Purchase",
      amount: 5.50,
      currency: "USD",
      date: Date.current,
      entryable: Transaction.new
    )

    get api_v1_transactions_url,
        params: { search: "Coffee" },
        headers: api_headers(@api_key)
    assert_response :success

    response_data = JSON.parse(response.body)
    found_transaction = response_data["transactions"].find { |t| t["id"] == entry.transaction.id }
    assert_not_nil found_transaction, "Should find the coffee transaction"
  end

  test "should paginate transactions" do
    get api_v1_transactions_url,
        params: { page: 1, per_page: 5 },
        headers: api_headers(@api_key)
    assert_response :success

    response_data = JSON.parse(response.body)
    assert response_data["transactions"].size <= 5
    assert_equal 1, response_data["pagination"]["page"]
    assert_equal 5, response_data["pagination"]["per_page"]
  end

  test "should reject index request without API key" do
    get api_v1_transactions_url
    assert_response :unauthorized
  end

  test "should reject index request with invalid API key" do
    get api_v1_transactions_url, headers: { "X-Api-Key" => "invalid-key" }
    assert_response :unauthorized
  end

  # SHOW action tests
  test "should show transaction with valid API key" do
    get api_v1_transaction_url(@transaction), headers: api_headers(@api_key)
    assert_response :success

    response_data = JSON.parse(response.body)
    assert_equal @transaction.id, response_data["id"]
    assert response_data.key?("name")
    assert response_data.key?("amount")
    assert_amount_cents_fields(response_data)
    assert response_data.key?("date")
    assert response_data.key?("account")
  end

  test "should show transaction with read-only API key" do
    get api_v1_transaction_url(@transaction), headers: api_headers(@read_only_api_key)
    assert_response :success
  end

  test "should return 404 for non-existent transaction" do
    get api_v1_transaction_url(999999), headers: api_headers(@api_key)
    assert_response :not_found
  end

  test "should reject show request without API key" do
    get api_v1_transaction_url(@transaction)
    assert_response :unauthorized
  end

  # CREATE action tests
  test "should create transaction with valid parameters" do
    transaction_params = {
      transaction: {
        account_id: @account.id,
        name: "Test Transaction",
        amount: 25.00,
        date: Date.current,
        currency: "USD",
        nature: "expense"
      }
    }

    assert_difference("@account.entries.count", 1) do
      post api_v1_transactions_url,
           params: transaction_params,
           headers: api_headers(@api_key)
    end

    assert_response :created
    response_data = JSON.parse(response.body)
    assert_equal "Test Transaction", response_data["name"]
    assert_equal @account.id, response_data["account"]["id"]
  end

  test "should create transaction with exchange_rate" do
    transaction_params = {
      transaction: {
        account_id: @account.id,
        name: "FX test",
        amount: 100,
        date: Date.current,
        currency: "EUR",
        nature: "expense",
        exchange_rate: "1.0823"
      }
    }

    post api_v1_transactions_url,
         params: transaction_params,
         headers: api_headers(@api_key)

    assert_response :created
    response_data = JSON.parse(response.body)
    assert_equal "1.0823", response_data["exchange_rate"]

    created_entry = @account.entries.find_by!(name: "FX test")
    assert_equal "1.0823", created_entry.transaction.exchange_rate
  end

  test "should reject invalid exchange_rate" do
    transaction_params = {
      transaction: {
        account_id: @account.id,
        name: "Bad FX",
        amount: 100,
        date: Date.current,
        nature: "expense",
        exchange_rate: "-5"
      }
    }

    post api_v1_transactions_url,
         params: transaction_params,
         headers: api_headers(@api_key)

    assert_response :unprocessable_entity
  end

  test "should reject create with read-only API key" do
    transaction_params = {
      transaction: {
        account_id: @account.id,
        name: "Test Transaction",
        amount: 25.00,
        date: Date.current
      }
    }

    post api_v1_transactions_url,
         params: transaction_params,
         headers: api_headers(@read_only_api_key)
    assert_response :forbidden
  end

  test "should reject create with invalid parameters" do
    transaction_params = {
      transaction: {
        # Missing required fields
        name: "Test Transaction"
      }
    }

    post api_v1_transactions_url,
         params: transaction_params,
         headers: api_headers(@api_key)
    assert_response :unprocessable_entity
  end

  test "should reject create without API key" do
    post api_v1_transactions_url, params: { transaction: { name: "Test" } }
    assert_response :unauthorized
  end

  # UPDATE action tests
  test "should update transaction with valid parameters" do
    update_params = {
      transaction: {
        name: "Updated Transaction Name",
        amount: 30.00
      }
    }

    put api_v1_transaction_url(@transaction),
        params: update_params,
        headers: api_headers(@api_key)
    assert_response :success

    response_data = JSON.parse(response.body)
    assert_equal "Updated Transaction Name", response_data["name"]
  end

  test "should reject update with read-only API key" do
    update_params = {
      transaction: {
        name: "Updated Transaction Name"
      }
    }

    put api_v1_transaction_url(@transaction),
        params: update_params,
        headers: api_headers(@read_only_api_key)
    assert_response :forbidden
  end

  test "should reject update for non-existent transaction" do
    put api_v1_transaction_url(999999),
        params: { transaction: { name: "Test" } },
        headers: api_headers(@api_key)
    assert_response :not_found
  end

  test "should reject update without API key" do
    put api_v1_transaction_url(@transaction), params: { transaction: { name: "Test" } }
    assert_response :unauthorized
  end

  test "should preserve tags when tag_ids not provided in update" do
    # Set up transaction with existing tags
    original_tags = [ Tag.first, Tag.second ]
    @transaction.tags = original_tags
    @transaction.save!

    # Update only the name, without providing tag_ids
    update_params = {
      transaction: {
        name: "Updated Name Only"
      }
    }

    put api_v1_transaction_url(@transaction),
        params: update_params,
        headers: api_headers(@api_key)
    assert_response :success

    @transaction.reload
    assert_equal "Updated Name Only", @transaction.entry.name
    # Tags should be preserved since tag_ids was not in the request
    assert_equal original_tags.map(&:id).sort, @transaction.tag_ids.sort
  end

  test "should clear tags when empty tag_ids explicitly provided in update" do
    # Set up transaction with existing tags
    @transaction.tags = [ Tag.first, Tag.second ]
    @transaction.save!

    # Explicitly provide empty tag_ids to clear tags
    update_params = {
      transaction: {
        name: "Updated Name",
        tag_ids: []
      }
    }

    put api_v1_transaction_url(@transaction),
        params: update_params,
        headers: api_headers(@api_key)
    assert_response :success

    @transaction.reload
    # Tags should be cleared since tag_ids was explicitly provided as empty
    assert_empty @transaction.tags
  end

  test "should update tags when tag_ids explicitly provided in update" do
    # Set up transaction with one tag
    @transaction.tags = [ Tag.first ]
    @transaction.save!

    new_tags = [ Tag.second ]

    update_params = {
      transaction: {
        tag_ids: new_tags.map(&:id)
      }
    }

    put api_v1_transaction_url(@transaction),
        params: update_params,
        headers: api_headers(@api_key)
    assert_response :success

    @transaction.reload
    assert_equal new_tags.map(&:id), @transaction.tag_ids
  end

  # DESTROY action tests
  test "should destroy transaction" do
  entry_to_delete = @account.entries.create!(
    name: "Transaction to Delete",
    amount: 10.00,
    currency: "USD",
    date: Date.current,
    entryable: Transaction.new
  )
  transaction_to_delete = entry_to_delete.transaction

  assert_difference("@account.entries.count", -1) do
    delete api_v1_transaction_url(transaction_to_delete), headers: api_headers(@api_key)
  end

  assert_response :success
  response_data = JSON.parse(response.body)
  assert response_data.key?("message")
end

  test "should reject destroy with read-only API key" do
    delete api_v1_transaction_url(@transaction), headers: api_headers(@read_only_api_key)
    assert_response :forbidden
  end

  test "should reject destroy for non-existent transaction" do
    delete api_v1_transaction_url(999999), headers: api_headers(@api_key)
    assert_response :not_found
  end

  test "should reject destroy without API key" do
    delete api_v1_transaction_url(@transaction)
    assert_response :unauthorized
  end

  # JSON structure tests
  test "transaction JSON should have expected structure" do
    get api_v1_transaction_url(@transaction), headers: api_headers(@api_key)
    assert_response :success

    transaction_data = JSON.parse(response.body)

    # Basic fields
    assert transaction_data.key?("id")
    assert transaction_data.key?("date")
    assert transaction_data.key?("amount")
    assert transaction_data.key?("currency")
    assert transaction_data.key?("name")
    assert transaction_data.key?("classification")
    assert transaction_data.key?("created_at")
    assert transaction_data.key?("updated_at")

    # Account information
    assert transaction_data.key?("account")
    assert transaction_data["account"].key?("id")
    assert transaction_data["account"].key?("name")
    assert transaction_data["account"].key?("account_type")

    # Optional fields should be present (even if nil)
    assert transaction_data.key?("category")
    assert transaction_data.key?("merchant")
    assert transaction_data.key?("tags")
    assert transaction_data.key?("transfer")
    assert transaction_data.key?("notes")
    assert transaction_data.key?("has_invoice_photo")
    assert transaction_data.key?("invoice_photo")
  end

  test "should upload, stream, replace, and delete invoice photo via API" do
    file = fixture_file_upload("receipt.jpg", "image/jpeg")

    post upload_invoice_photo_api_v1_transaction_url(@transaction),
         params: { invoice_photo: file },
         headers: api_headers(@api_key)

    assert_response :success
    data = JSON.parse(response.body)
    assert_equal true, data["has_invoice_photo"]
    assert_equal "receipt.jpg", data.dig("invoice_photo", "filename")
    assert_equal "image/jpeg", data.dig("invoice_photo", "content_type")
    assert_equal "/api/v1/transactions/#{@transaction.id}/invoice_photo", data.dig("invoice_photo", "url")
    assert @transaction.reload.attachments.attached?

    get invoice_photo_api_v1_transaction_url(@transaction), headers: api_headers(@read_only_api_key)
    assert_response :success
    assert_equal "image/jpeg", response.media_type

    delete delete_invoice_photo_api_v1_transaction_url(@transaction), headers: api_headers(@api_key)
    assert_response :success
    data = JSON.parse(response.body)
    assert_equal false, data["has_invoice_photo"]
    assert_nil data["invoice_photo"]
    assert_not @transaction.reload.attachments.attached?

    get invoice_photo_api_v1_transaction_url(@transaction), headers: api_headers(@read_only_api_key)
    assert_response :not_found
  end

  test "should reject invalid invoice photo content type via API" do
    invalid_file = fixture_file_upload("test.txt", "text/plain")

    post upload_invoice_photo_api_v1_transaction_url(@transaction),
         params: { invoice_photo: invalid_file },
         headers: api_headers(@api_key)

    assert_response :unprocessable_entity
    body = JSON.parse(response.body)
    assert_equal "validation_failed", body["error"]
    assert_not @transaction.reload.attachments.attached?
  end

  test "should block invoice photo upload/delete on read-only account or read-only key or other family" do
    file = fixture_file_upload("receipt.jpg", "image/jpeg")

    post upload_invoice_photo_api_v1_transaction_url(@transaction),
         params: { invoice_photo: file },
         headers: api_headers(@read_only_api_key)
    assert_response :forbidden

    restricted_user = users(:family_member)
    restricted_user.api_keys.active.destroy_all
    restricted_key = ApiKey.create!(
      user: restricted_user,
      name: "Restricted Write Key",
      scopes: [ "read_write" ],
      source: "mobile",
      display_key: "test_restricted_#{SecureRandom.hex(8)}"
    )
    Redis.new.del("api_rate_limit:#{restricted_key.id}")

    read_only_entry = accounts(:credit_card).entries.create!(
      name: "Read Only Card Purchase",
      amount: 25.00,
      currency: "USD",
      date: Date.current,
      entryable: Transaction.new
    )
    read_only_txn = read_only_entry.transaction

    post upload_invoice_photo_api_v1_transaction_url(read_only_txn),
         params: { invoice_photo: file },
         headers: api_headers(restricted_key)
    assert_response :forbidden
    assert_not read_only_txn.reload.attachments.attached?

    delete delete_invoice_photo_api_v1_transaction_url(read_only_txn),
           headers: api_headers(restricted_key)
    assert_response :forbidden

    other_family = Family.create!(name: "Other Family")
    other_account = Account.create!(family: other_family, name: "Other Acc", currency: "USD", balance: 0, accountable: Depository.new)
    other_entry = other_account.entries.create!(
      name: "Other Family Purchase",
      amount: 15.00,
      currency: "USD",
      date: Date.current,
      entryable: Transaction.new
    )

    get invoice_photo_api_v1_transaction_url(other_entry.transaction), headers: api_headers(@read_only_api_key)
    assert_response :not_found

    post upload_invoice_photo_api_v1_transaction_url(other_entry.transaction),
         params: { invoice_photo: file },
         headers: api_headers(@api_key)
    assert_response :not_found
  end

  test "transactions with transfers should include transfer information" do
    # Create a transfer between two accounts to test transfer rendering
    from_account = @family.accounts.create!(
      name: "Transfer From Account",
      balance: 1000,
      currency: "USD",
      accountable: Depository.new
    )

    to_account = @family.accounts.create!(
      name: "Transfer To Account",
      balance: 0,
      currency: "USD",
      accountable: Depository.new
    )

    transfer = Transfer::Creator.new(
      family: @family,
      source_account_id: from_account.id,
      destination_account_id: to_account.id,
      date: Date.current,
      amount: 100
    ).create

    get api_v1_transaction_url(transfer.inflow_transaction), headers: api_headers(@api_key)
    assert_response :success

    transaction_data = JSON.parse(response.body)
    assert_not_nil transaction_data["transfer"]
    assert transaction_data["transfer"].key?("id")
    assert transaction_data["transfer"].key?("amount")
    assert transaction_data["transfer"].key?("currency")
    assert transaction_data["transfer"].key?("other_account")
  end

  test "index action does not cause N+1 queries when rendering transfer transactions" do
    from_account = @family.accounts.create!(
      name: "N+1 Test From Account",
      balance: 10000,
      currency: "USD",
      accountable: Depository.new
    )

    to_account = @family.accounts.create!(
      name: "N+1 Test To Account",
      balance: 0,
      currency: "USD",
      accountable: Depository.new
    )

    # Create 5 transfers (which creates 10 transactions)
    5.times do |i|
      Transfer::Creator.new(
        family: @family,
        source_account_id: from_account.id,
        destination_account_id: to_account.id,
        date: Date.current,
        amount: 100 + i
      ).create
    end

    queries = []
    counter = ->(name, start, finish, id, payload) {
      unless payload[:name] == "SCHEMA" || payload[:sql].include?("SAVEPOINT") || payload[:sql].include?("TRANSACTION")
        queries << payload[:sql]
      end
    }

    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      get api_v1_transactions_url, params: { per_page: 50 }, headers: api_headers(@api_key)
    end

    assert_response :success

    # Ensure no individual transaction query was repeated per row during rendering.
    # Without eager loading, rendering 10 transfer transactions triggers queries for each transaction's
    # transfer outflow_transaction / inflow_transaction and entry/account.
    # With full eager loading, queries should be a small, bounded number that does not grow with the
    # number of transactions. Verified locally: 5 transfers (10 txns) and 20 transfers (40 txns) both
    # produce exactly 21 queries - constant, not the 15 originally guessed here without measuring.
    assert_operator queries.size, :<=, 25, "Expected bounded query count without N+1 regression, got #{queries.size} queries:\n#{queries.join("\n")}"
  end

  # ANALYZE_INVOICE & PARSE_TEXT AI quick-capture tests
  test "analyze_invoice extracts invoice data and returns matched suggestions" do
    merchant = @family.merchants.create!(
      name: "Supermercado Stock",
      commercial_name: "Supermercado Stock",
      tax_id: "80012345-6"
    )
    groceries_cat = @family.categories.create!(
      name: "Supermercado",
      color: "#10b981",
      lucide_icon: "shopping-cart"
    )
    @account.entries.create!(
      name: "Supermercado Stock",
      amount: 120.0,
      currency: @account.currency,
      date: Date.current - 2.days,
      entryable: Transaction.new(family: @family, merchant: merchant, category: groceries_cat)
    )

    fake_provider = Object.new
    fake_provider.define_singleton_method(:analyze_invoice) do |**|
      Provider::Response.new(
        success?: true,
        data: {
          merchant: "Supermercado Stock",
          legal_name: "Retail S.A.",
          commercial_name: "Supermercado Stock",
          date: "2026-12-07",
          amount: 185_000.0,
          currency: "PYG",
          invoice_number: "001-002-0009876",
          tax_id: "80012345-6",
          line_items: [ { description: "Compra varia", quantity: 1.0, unit_price: 185_000.0, total: 185_000.0 } ],
          payment_method: "card",
          direction: "expense",
          summary: "Compra de supermercado"
        },
        error: nil
      )
    end

    file = fixture_file_upload("receipt.jpg", "image/jpeg")

    Provider::Registry.stubs(:get_provider).with(:openai).returns(fake_provider)
    UsageQuota.stubs(:llm_quota_exceeded?).returns(false)

    post analyze_invoice_api_v1_transactions_url,
         params: { invoice_photo: file },
         headers: api_headers(@api_key)

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal "001-002-0009876", body.dig("invoice", "invoice_number")
    assert_equal "Supermercado Stock", body.dig("suggestion", "name")
    assert_equal 185_000.0, body.dig("suggestion", "amount")
    assert_equal "PYG", body.dig("suggestion", "currency")
    assert_equal merchant.id, body.dig("suggestion", "suggested_merchant", "id")
    assert_equal groceries_cat.id, body.dig("suggestion", "suggested_category", "id")
    assert_not_nil body.dig("suggestion", "suggested_account", "id")
    assert_equal 1, body.dig("suggestion", "line_items")&.size
    assert_equal 185_000.0, body.dig("suggestion", "line_items", 0, "unit_price")
    assert merchant.merchant_catalog_items.exists?(commercial_item_name: "Compra varia", reference_unit_price: 185_000)
  end

  test "analyze_invoice enforces auth, write scope, and file validation" do
    file = fixture_file_upload("receipt.jpg", "image/jpeg")

    post analyze_invoice_api_v1_transactions_url, params: { invoice_photo: file }
    assert_response :unauthorized

    post analyze_invoice_api_v1_transactions_url,
         params: { invoice_photo: file },
         headers: api_headers(@read_only_api_key)
    assert_response :forbidden

    post analyze_invoice_api_v1_transactions_url,
         params: {},
         headers: api_headers(@api_key)
    assert_response :unprocessable_entity

    invalid_file = fixture_file_upload("test.txt", "text/plain")
    post analyze_invoice_api_v1_transactions_url,
         params: { invoice_photo: invalid_file },
         headers: api_headers(@api_key)
    assert_response :unprocessable_entity

    Provider::Registry.stubs(:get_provider).with(:openai).returns(nil)
    post analyze_invoice_api_v1_transactions_url,
         params: { invoice_photo: file },
         headers: api_headers(@api_key)
    assert_response :service_unavailable
  end

  test "parse_text parses multiple free-text movements with category and account suggestions" do
    food_cat = @family.categories.create!(name: "Comida", color: "#f97316", lucide_icon: "utensils")
    transport_cat = @family.categories.create!(name: "Transporte", color: "#3b82f6", lucide_icon: "car")

    fake_provider = Object.new
    fake_provider.define_singleton_method(:extract_text_transactions) do |**|
      Provider::Response.new(
        success?: true,
        data: {
          items: [
            {
              name: "Almuerzo",
              merchant: "Almuerzo",
              amount: 25_000.0,
              currency: "PYG",
              date: "2026-12-07",
              direction: "expense",
              category_name: "Comida",
              payment_method: nil,
              notes: nil
            },
            {
              name: "Uber",
              merchant: "Uber",
              amount: 12_000.0,
              currency: "PYG",
              date: "2026-12-07",
              direction: "expense",
              category_name: "Transporte",
              payment_method: "card",
              notes: nil
            }
          ]
        },
        error: nil
      )
    end

    Provider::Registry.stubs(:get_provider).with(:openai).returns(fake_provider)
    UsageQuota.stubs(:llm_quota_exceeded?).returns(false)

    post parse_text_api_v1_transactions_url,
         params: { text: "Almuerzo 25 mil + Uber 12k" },
         headers: api_headers(@api_key),
         as: :json

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal 2, body["count"]
    assert_equal "Almuerzo", body["items"][0]["name"]
    assert_equal food_cat.id, body["items"][0].dig("suggested_category", "id")
    assert_equal "Uber", body["items"][1]["name"]
    assert_equal transport_cat.id, body["items"][1].dig("suggested_category", "id")
  end

  test "parse_text enforces auth, write scope, and non-blank text" do
    post parse_text_api_v1_transactions_url, params: { text: "Almuerzo 25k" }, as: :json
    assert_response :unauthorized

    post parse_text_api_v1_transactions_url,
         params: { text: "Almuerzo 25k" },
         headers: api_headers(@read_only_api_key),
         as: :json
    assert_response :forbidden

    post parse_text_api_v1_transactions_url,
         params: { text: "   " },
         headers: api_headers(@api_key),
         as: :json
    assert_response :unprocessable_entity
  end

  private

    def api_headers(api_key)
      { "X-Api-Key" => api_key.display_key }
    end

    # Validates agent-friendly numeric fields: type, sign invariants
    def assert_amount_cents_fields(txn_json)
      assert txn_json.key?("amount_cents"), "Expected amount_cents field"
      assert txn_json.key?("signed_amount_cents"), "Expected signed_amount_cents field"
      assert_kind_of Integer, txn_json["amount_cents"]
      assert_kind_of Integer, txn_json["signed_amount_cents"]
      assert_operator txn_json["amount_cents"], :>=, 0, "amount_cents must be non-negative"
      assert_equal txn_json["amount_cents"].abs, txn_json["signed_amount_cents"].abs,
                   "Absolute values of amount_cents and signed_amount_cents must match"
      if txn_json["classification"] == "income"
        assert_operator txn_json["signed_amount_cents"], :>=, 0,
                        "income transactions should have non-negative signed_amount_cents"
      else
        assert_operator txn_json["signed_amount_cents"], :<=, 0,
                        "non-income transactions should have non-positive signed_amount_cents"
      end
    end
end
