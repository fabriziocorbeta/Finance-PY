require "test_helper"

class AccountTest < ActiveSupport::TestCase
  include SyncableInterfaceTest, EntriesTestHelper, ActiveJob::TestHelper

  setup do
    @account = @syncable = accounts(:depository)
    @family = families(:dylan_family)
    @admin = users(:family_admin)
    @member = users(:family_member)
  end

  # Banks print the card digits inconsistently across notifications, so the
  # stored value has to be digits-only for the client to compare against.
  test "card_identifier keeps only digits" do
    { "••2269" => "2269", "** 2269" => "2269", "2744" => "2744", "....8394" => "8394" }.each do |input, expected|
      @account.update!(card_identifier: input)
      assert_equal expected, @account.reload.card_identifier, "input: #{input.inspect}"
    end
  end

  test "card_identifier blanks out to nil rather than empty string" do
    @account.update!(card_identifier: "••••")
    assert_nil @account.reload.card_identifier
  end

  test "card_identifier rejects anything that is not exactly four digits" do
    @account.card_identifier = "226"
    assert_not @account.valid?
    assert_includes @account.errors.attribute_names, :card_identifier
  end

  test "can destroy" do
    assert_difference "Account.count", -1 do
      @account.destroy
    end
  end

  test "create_and_sync calls sync_later by default" do
    Account.any_instance.expects(:sync_later).once

    account = Account.create_and_sync({
      family: @family,
      owner: @admin,
      name: "Test Account",
      balance: 100,
      currency: "USD",
      accountable_type: "Depository",
      accountable_attributes: {}
    })

    assert account.persisted?
    assert_equal "USD", account.currency
    assert_equal 100, account.balance
  end

  test "create_and_sync skips sync_later when skip_initial_sync is true" do
    Account.any_instance.expects(:sync_later).never

    account = Account.create_and_sync(
      {
        family: @family,
        owner: @admin,
        name: "Linked Account",
        balance: 500,
        currency: "EUR",
        accountable_type: "Depository",
        accountable_attributes: {}
      },
      skip_initial_sync: true
    )

    assert account.persisted?
    assert_equal "EUR", account.currency
    assert_equal 500, account.balance
  end

  test "create_and_sync creates opening anchor with correct currency" do
    Account.any_instance.stubs(:sync_later)

    account = Account.create_and_sync(
      {
        family: @family,
        owner: @admin,
        name: "Test Account",
        balance: 1000,
        currency: "GBP",
        accountable_type: "Depository",
        accountable_attributes: {}
      },
      skip_initial_sync: true
    )

    opening_anchor = account.valuations.opening_anchor.first
    assert_not_nil opening_anchor
    assert_equal "GBP", opening_anchor.entry.currency
    assert_equal 1000, opening_anchor.entry.amount
  end

  test "create_and_sync uses provided opening balance date" do
    Account.any_instance.stubs(:sync_later)
    opening_date = Time.zone.today

    account = Account.create_and_sync(
      {
        family: @family,
        owner: @admin,
        name: "Test Account",
        balance: 1000,
        currency: "USD",
        accountable_type: "Depository",
        accountable_attributes: {}
      },
      skip_initial_sync: true,
      opening_balance_date: opening_date
    )

    opening_anchor = account.valuations.opening_anchor.first
    assert_equal opening_date, opening_anchor.entry.date
  end

  test "gets short/long subtype label" do
    investment = Investment.new(subtype: "hsa")
    account = @family.accounts.create!(
      owner: @admin,
      name: "Test Investment",
      balance: 1000,
      currency: "USD",
      accountable: investment
    )

    assert_equal "HSA", account.short_subtype_label
    assert_equal "Health Savings Account", account.long_subtype_label

    # Test with nil subtype
    account.accountable.update!(subtype: nil)
    assert_equal "Investments", account.short_subtype_label
    assert_equal "Investments", account.long_subtype_label
  end

  # Tax treatment tests (TaxTreatable concern)

  test "tax_treatment delegates to accountable for Investment" do
    investment = Investment.new(subtype: "401k")
    account = @family.accounts.create!(
      owner: @admin,
      name: "Test 401k",
      balance: 1000,
      currency: "USD",
      accountable: investment
    )

    assert_equal :tax_deferred, account.tax_treatment
    assert_equal I18n.t("accounts.tax_treatments.tax_deferred"), account.tax_treatment_label
  end

  test "tax_treatment delegates to accountable for Crypto" do
    crypto = Crypto.new(tax_treatment: :taxable)
    account = @family.accounts.create!(
      owner: @admin,
      name: "Test Crypto",
      balance: 500,
      currency: "USD",
      accountable: crypto
    )

    assert_equal :taxable, account.tax_treatment
    assert_equal I18n.t("accounts.tax_treatments.taxable"), account.tax_treatment_label
  end

  test "tax_treatment returns nil for non-investment accounts" do
    # Depository accounts don't have tax_treatment
    assert_nil @account.tax_treatment
    assert_nil @account.tax_treatment_label
  end

  test "tax_advantaged? returns true for tax-advantaged accounts" do
    investment = Investment.new(subtype: "401k")
    account = @family.accounts.create!(
      owner: @admin,
      name: "Test 401k",
      balance: 1000,
      currency: "USD",
      accountable: investment
    )

    assert account.tax_advantaged?
    assert_not account.taxable?
  end

  test "tax_advantaged? returns false for taxable accounts" do
    investment = Investment.new(subtype: "brokerage")
    account = @family.accounts.create!(
      owner: @admin,
      name: "Test Brokerage",
      balance: 1000,
      currency: "USD",
      accountable: investment
    )

    assert_not account.tax_advantaged?
    assert account.taxable?
  end

  test "taxable? returns true for accounts without tax_treatment" do
    # Depository accounts
    assert @account.taxable?
    assert_not @account.tax_advantaged?
  end

  test "destroying account purges attached logo" do
    @account.logo.attach(
      io: StringIO.new("fake-logo-content"),
      filename: "logo.png",
      content_type: "image/png"
    )

    attachment_id = @account.logo.id
    assert ActiveStorage::Attachment.exists?(attachment_id)

    perform_enqueued_jobs do
      @account.destroy!
    end

    assert_not ActiveStorage::Attachment.exists?(attachment_id)
  end

  # Account sharing tests

  test "owned_by? returns true for account owner" do
    assert @account.owned_by?(@admin)
    assert_not @account.owned_by?(@member)
  end

  test "shared_with? returns true for owner and shared users" do
    assert @account.shared_with?(@admin) # owner
    # depository already shared with member via fixture
    assert @account.shared_with?(@member)
  end

  test "shared? returns true when account has shares" do
    account = accounts(:investment)
    account.account_shares.destroy_all
    assert_not account.shared?

    account.share_with!(@member, permission: "read_only")
    assert account.shared?
  end

  test "permission_for returns correct permission level" do
    assert_equal :owner, @account.permission_for(@admin)

    # depository already shared with member via fixture
    share = @account.account_shares.find_by(user: @member)
    share.update!(permission: "read_write")
    assert_equal :read_write, @account.permission_for(@member)
  end

  test "accessible_by scope returns owned and shared accounts" do
    # Clear existing shares for clean test
    AccountShare.delete_all

    admin_accessible = @family.accounts.accessible_by(@admin)
    member_accessible = @family.accounts.accessible_by(@member)

    # Admin owns all fixture accounts
    assert_equal @family.accounts.count, admin_accessible.count
    # Member has no access (no shares, no owned accounts)
    assert_equal 0, member_accessible.count

    # Share one account
    @account.share_with!(@member, permission: "read_only")
    member_accessible = @family.accounts.accessible_by(@member)
    assert_equal 1, member_accessible.count
    assert_includes member_accessible, @account
  end

  test "included_in_finances_for scope respects include_in_finances flag" do
    AccountShare.delete_all

    @account.share_with!(@member, permission: "read_only", include_in_finances: true)
    assert_includes @family.accounts.included_in_finances_for(@member), @account

    share = @account.account_shares.find_by(user: @member)
    share.update!(include_in_finances: false)
    assert_not_includes @family.accounts.included_in_finances_for(@member), @account
  end

  test "auto_share_with_family creates shares for all non-owner members" do
    @family.update!(default_account_sharing: "private")

    account = Account.create_and_sync({
      family: @family,
      owner: @admin,
      name: "New Shared Account",
      balance: 100,
      currency: "USD",
      accountable_type: "Depository",
      accountable_attributes: {}
    })

    assert_difference -> { AccountShare.count }, @family.users.where.not(id: @admin.id).count do
      account.auto_share_with_family!
    end

    share = account.account_shares.find_by(user: @member)
    assert_not_nil share
    assert_equal "read_write", share.permission
    assert share.include_in_finances?
  end

  # Syncable memoization & batching tests

  test "syncing? memoizes false without querying database again" do
    @account.syncs.destroy_all
    assert_not @account.syncing?

    # Verify subsequent call uses instance variable memoization
    @account.expects(:syncs).never
    assert_not @account.syncing?
  end

  test "syncing writer overrides syncing? without querying database" do
    @account.syncing = true
    @account.expects(:syncs).never
    assert @account.syncing?

    @account.syncing = false
    assert_not @account.syncing?
  end

  test "syncing_account_ids_for returns set of syncing account ids for family" do
    @account.syncs.destroy_all
    assert_empty Account.syncing_account_ids_for(@family)

    sync = @account.syncs.create!
    syncing_ids = Account.syncing_account_ids_for(@family)
    assert_includes syncing_ids, @account.id
  end

  test "bank_logo_asset resolves local SVG for known Paraguayan entities and returns nil for generic accounts" do
    itau_account = @family.accounts.create!(
      owner: @admin,
      name: "ITAÚ Caja de Ahorro",
      balance: 1_000_000,
      currency: "PYG",
      accountable: Depository.new
    )
    assert_equal "banks/itau_py.svg", itau_account.bank_logo_asset
    assert_equal "Itaú Paraguay", itau_account.display_institution_name

    basa_cap = @family.accounts.create!(
      owner: @admin,
      name: "Basa Capital",
      balance: 5_000_000,
      currency: "PYG",
      accountable: Investment.new
    )
    assert_equal "banks/basa_capital.png", basa_cap.bank_logo_asset

    takenos = @family.accounts.create!(
      owner: @admin,
      name: "Takenos",
      balance: 500,
      currency: "USD",
      accountable: Investment.new
    )
    assert_equal "banks/takenos.png", takenos.bank_logo_asset

    cc_account = @family.accounts.create!(
      owner: @admin,
      name: "Mi Tarjeta Principal",
      balance: 500_000,
      currency: "PYG",
      accountable: CreditCard.new(issuer_code: "ueno")
    )
    assert_equal "banks/ueno.svg", cc_account.bank_logo_asset

    generic_account = @family.accounts.create!(
      owner: @admin,
      name: "Activos - Relojes",
      balance: 2_175_000,
      currency: "PYG",
      accountable: OtherAsset.new
    )
    assert_nil generic_account.bank_logo_asset
    assert_nil generic_account.display_institution_name
  end

  test "scheduled savings linked to bank account exposes frozen balance and inherits bank logo" do
    bank = @family.accounts.create!(
      owner: @admin,
      name: "Banco ITAU",
      balance: 1_200_000,
      currency: "PYG",
      accountable: Depository.new
    )

    savings = @family.accounts.create!(
      owner: @admin,
      name: "Ahorro Programado",
      balance: 500_000,
      currency: "PYG",
      linked_account: bank,
      accountable: Investment.new(subtype: "scheduled_savings")
    )

    assert savings.scheduled_savings?
    assert_equal "banks/itau_py.svg", savings.bank_logo_asset
    assert bank.has_frozen_balance?
    assert_equal 500_000.to_d, bank.frozen_balance
    assert_equal Money.new(500_000, "PYG"), bank.frozen_balance_money
    assert_equal Money.new(1_700_000, "PYG"), bank.total_with_frozen_money

    # Cannot link to non-depository or self
    invalid = @family.accounts.build(
      owner: @admin,
      name: "Invalid",
      balance: 100,
      currency: "PYG",
      linked_account: savings,
      accountable: Depository.new
    )
    assert_not invalid.valid?
    assert_includes invalid.errors.attribute_names, :linked_account
  end
end
