module AccountsHelper
  def summary_card(title:, &block)
    content = capture(&block)
    render "accounts/summary_card", title: title, content: content
  end

  def sync_path_for(account)
    # Always use the account sync path, which handles syncing all providers
    sync_account_path(account)
  end

  # Returns an approximate target-currency equivalent (e.g. "≈ 366.555 ₲")
  # when an account is denominated in a different currency than its parent group.
  def converted_account_balance_label(account, target_currency, precision: nil)
    return nil if account.currency == target_currency || !account.respond_to?(:converted_balance)

    money = Money.new(account.converted_balance, target_currency)
    options = precision.nil? ? {} : { precision: precision }
    "≈ #{format_money(money, options)}"
  end
end
