class Current < ActiveSupport::CurrentAttributes
  attribute :user_agent, :ip_address, :financial_scope

  attribute :session

  delegate :family, to: :user, allow_nil: true

  def user
    impersonated_user || session&.user
  end

  def impersonated_user
    ims = session&.active_impersonator_session
    ims.impersonated if ims&.active?
  end

  def true_user
    session&.user
  end

  def accessible_accounts
    return family&.accounts unless user
    user.accessible_accounts
  end

  def finance_accounts
    return family&.accounts unless user
    user.finance_accounts
  end

  def accessible_entries
    return family&.entries unless user
    family.entries.joins(:account).merge(Account.accessible_by(user))
  end

  def active_financial_scope
    %w[all personal business].include?(financial_scope.to_s) ? financial_scope.to_s : "all"
  end
end
