require "test_helper"

class UIAccountChartTest < ViewComponent::TestCase
  setup do
    @account = accounts(:investment)
    @account.update!(balance: 57.38, cash_balance: 34.17, currency: "USD")
  end

  test "renders total, liquid cash, and invested breakdown for investment account in es" do
    I18n.with_locale(:es) do
      render_inline(UI::Account::Chart.new(account: @account))
      assert_selector "[data-testid='investment-balance-breakdown']"
      assert_text "Total:"
      assert_text "Monto líquido:"
      assert_text "Invertido:"
      assert_text "$57.38"
      assert_text "$34.17"
      assert_text "$23.21"
    end
  end

  test "does not render investment breakdown for depository account" do
    depository = accounts(:depository)
    render_inline(UI::Account::Chart.new(account: depository))
    assert_no_selector "[data-testid='investment-balance-breakdown']"
  end
end
