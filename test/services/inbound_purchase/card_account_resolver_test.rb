# frozen_string_literal: true

require "test_helper"

class InboundPurchase::CardAccountResolverTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @user = users(:family_admin)
    @resolver = InboundPurchase::CardAccountResolver.new(family: @family, user: @user)

    @itau_account = @family.accounts.create!(
      owner: @user,
      name: "Itaú Visa Infinite",
      balance: 0,
      currency: "PYG",
      institution_name: "Itaú Paraguay",
      card_identifier: "4421",
      accountable: CreditCard.new(
        issuer_code: "itau_py",
        card_network: "visa",
        wallet_card_name: "Itau Visa Infinite"
      )
    )

    @ueno_account = @family.accounts.create!(
      owner: @user,
      name: "ueno Mastercard",
      balance: 0,
      currency: "PYG",
      institution_name: "ueno bank",
      card_identifier: "8899",
      accountable: CreditCard.new(
        issuer_code: "ueno",
        card_network: "mastercard",
        wallet_card_name: "ueno Black"
      )
    )
  end

  test "resolves by explicit account_id first" do
    resolved = @resolver.resolve(account_id: @ueno_account.id, wallet_card_name: "Itau Visa Infinite")
    assert_equal @ueno_account, resolved
  end

  test "resolves by case-insensitive trimmed wallet_card_name" do
    resolved = @resolver.resolve(wallet_card_name: "  itau visa infinite ")
    assert_equal @itau_account, resolved
  end

  test "resolves by card_identifier last 4 digits" do
    resolved = @resolver.resolve(card_identifier: "**** 8899")
    assert_equal @ueno_account, resolved
  end

  test "resolves by unique institution_name or BankCatalog name" do
    resolved = @resolver.resolve(institution_name: "ueno bank")
    assert_equal @ueno_account, resolved
  end

  test "falls back to user default_account_id" do
    @user.update!(default_account: @itau_account)
    resolved = @resolver.resolve(wallet_card_name: "Unmapped Card")
    assert_equal @itau_account, resolved
  end

  test "raises AmbiguousAccountError when multiple cards share wallet_card_name or card_identifier" do
    @family.accounts.create!(
      owner: @user,
      name: "Duplicate Wallet Card",
      balance: 0,
      currency: "PYG",
      card_identifier: "4421",
      accountable: CreditCard.new(wallet_card_name: "Itau Visa Infinite")
    )

    assert_raises(InboundPurchase::CardAccountResolver::AmbiguousAccountError) do
      @resolver.resolve(wallet_card_name: "Itau Visa Infinite")
    end

    assert_raises(InboundPurchase::CardAccountResolver::AmbiguousAccountError) do
      @resolver.resolve(card_identifier: "4421")
    end
  end

  test "raises AccountNotFoundError when nothing matches and no default exists" do
    @user.update!(default_account: nil)

    assert_raises(InboundPurchase::CardAccountResolver::AccountNotFoundError) do
      @resolver.resolve(wallet_card_name: "Unknown Card")
    end
  end
end
