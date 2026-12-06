require "test_helper"

class PagesControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  setup do
    sign_in @user = users(:family_admin)
    @intro_user = users(:intro_user)
    @family = @user.family
  end

  test "dashboard" do
    get root_path
    assert_response :ok
  end

  test "dashboard schedules async queries" do
    accounts_relation = @user.accessible_accounts.visible.with_attached_logo.load_async
    assert_equal true, accounts_relation.scheduled?
  end

  test "intro page requires guest role" do
    get intro_path

    assert_redirected_to root_path
    assert_equal "Intro is only available to guest users.", flash[:alert]
  end

  test "intro page is accessible for guest users" do
    sign_in @intro_user

    get intro_path

    assert_response :ok
  end

  test "dashboard renders sankey chart with subcategories" do
    # Create parent category with subcategory
    parent_category = @family.categories.create!(name: "Shopping", color: "#FF5733")
    subcategory = @family.categories.create!(name: "Groceries", parent: parent_category, color: "#33FF57")

    # Create transactions using helper
    create_transaction(account: @family.accounts.first, name: "General shopping", amount: 100, category: parent_category)
    create_transaction(account: @family.accounts.first, name: "Grocery store", amount: 50, category: subcategory)

    get root_path
    assert_response :ok
    assert_select "[data-controller='sankey-chart']"
  end

  test "dashboard renders bank entity logos in open balance sheet groups" do
    @family.accounts.create!(
      owner: @user,
      name: "ITAÚ",
      balance: 3_381_037,
      currency: @family.currency,
      accountable: Depository.new
    )
    @family.accounts.create!(
      owner: @user,
      name: "Basa Capital",
      balance: 8_381_062,
      currency: @family.currency,
      accountable: Investment.new
    )

    get root_path
    assert_response :ok
    assert_select "#balance-sheet details[open]", minimum: 1
    assert_select "#balance-sheet img[src*='itau_py']"
    assert_select "#balance-sheet img[src*='basa_capital']"
  end

  test "dashboard shows frozen balance on linked bank account and bank logo on Ahorro Programado" do
    bank = @family.accounts.create!(
      owner: @user,
      name: "Banco ITAU",
      balance: 1_500_000,
      currency: @family.currency,
      accountable: Depository.new
    )
    @family.accounts.create!(
      owner: @user,
      name: "Ahorro Programado",
      balance: 400_000,
      currency: @family.currency,
      linked_account: bank,
      accountable: Investment.new(subtype: "scheduled_savings")
    )

    get root_path
    assert_response :ok
    assert_select "#balance-sheet", text: /Congelado:/
    assert_select "#balance-sheet", text: /Congelado · Banco ITAU/
  end

  test "dashboard and sidebar show converted family-currency equivalent for foreign-currency accounts" do
    @family.update!(currency: "PYG")
    ExchangeRate.create!(from_currency: "USD", to_currency: "PYG", date: Date.current, rate: 6300)
    @family.accounts.create!(
      owner: @user,
      name: "Takenos",
      balance: 58.21,
      currency: "USD",
      accountable: Investment.new
    )

    get root_path
    assert_response :ok
    assert_select "#balance-sheet", text: /≈/
    assert_select "#account-sidebar-tabs", text: /≈/
  end

  test "changelog" do
    VCR.use_cassette("git_repository_provider/fetch_latest_release_notes") do
      get changelog_path
      assert_response :ok
    end
  end

  test "changelog with nil release notes" do
    # Mock the GitHub provider to return nil (simulating API failure or no releases)
    github_provider = mock
    github_provider.expects(:fetch_latest_release_notes).returns(nil)
    Provider::Registry.stubs(:get_provider).with(:github).returns(github_provider)

    get changelog_path
    assert_response :ok
    assert_select "h2", text: "Release notes unavailable"
    assert_select "a[href='https://github.com/we-promise/sure/releases']"
  end

  test "changelog with incomplete release notes" do
    # Mock the GitHub provider to return incomplete data (missing some fields)
    github_provider = mock
    incomplete_data = {
      avatar: nil,
      username: "maybe-finance",
      name: "Test Release",
      published_at: nil,
      body: nil
    }
    github_provider.expects(:fetch_latest_release_notes).returns(incomplete_data)
    Provider::Registry.stubs(:get_provider).with(:github).returns(github_provider)

    get changelog_path
    assert_response :ok
    assert_select "h2", text: "Test Release"
    # Should not crash even with nil values
  end
end
