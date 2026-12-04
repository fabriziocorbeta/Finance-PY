# frozen_string_literal: true

module InboundPurchase
  class CardAccountResolver
    class Error < StandardError; end
    class AmbiguousAccountError < Error; end
    class AccountNotFoundError < Error; end

    UUID_PATTERN = /\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/i

    def initialize(family:, user: nil)
      @family = family
      @user = user
    end

    def resolve(account_id: nil, wallet_card_name: nil, card_identifier: nil, card_last_four: nil, institution_name: nil, default_account_id: nil)
      raise AccountNotFoundError, "Family is required to resolve account" if @family.nil?

      # 1. Explicit account_id
      if account_id.present?
        id_str = account_id.to_s.strip
        raise AccountNotFoundError, "Unknown account_id: #{id_str}" unless id_str.match?(UUID_PATTERN)

        account = writable_accounts_scope.find_by(id: id_str)
        raise AccountNotFoundError, "Unknown account_id: #{id_str}" if account.nil?

        return account
      end

      # 2. Exact wallet_card_name match (case-insensitive)
      if wallet_card_name.present?
        matched = resolve_by_wallet_card_name(wallet_card_name)
        return matched if matched
      end

      # 3. Last 4 digits (card_identifier)
      raw_digits = (card_identifier.presence || card_last_four.presence).to_s.gsub(/\D/, "")
      if raw_digits.length >= 4
        matched = resolve_by_card_identifier(raw_digits.last(4))
        return matched if matched
      end

      # 4. Unique institution match
      if institution_name.present?
        matched = resolve_by_institution(institution_name)
        return matched if matched
      end

      # 5. Default account fallback
      fallback_id = default_account_id.presence || @user&.default_account_id
      if fallback_id.present? && fallback_id.to_s.match?(UUID_PATTERN)
        account = writable_accounts_scope.find_by(id: fallback_id)
        return account if account
      end

      raise AccountNotFoundError, "No matching writable account found. Specify account_id, wallet_card_name, card_identifier, or set a default account."
    end

    private

      def writable_accounts_scope
        scope = @family.accounts.visible
        @user ? scope.merge(Account.writable_by(@user)) : scope
      end

      def resolve_by_wallet_card_name(wallet_card_name)
        target = wallet_card_name.to_s.strip.downcase
        return nil if target.blank?

        matches = writable_accounts_scope
          .joins("INNER JOIN credit_cards ON credit_cards.id = accounts.accountable_id AND accounts.accountable_type = 'CreditCard'")
          .where("LOWER(TRIM(credit_cards.wallet_card_name)) = ?", target)
          .to_a

        return nil if matches.empty?
        if matches.size > 1
          raise AmbiguousAccountError, "Multiple cards match wallet_card_name '#{wallet_card_name}'. Use unique Apple Wallet card names."
        end

        matches.first
      end

      def resolve_by_card_identifier(four_digits)
        matches = writable_accounts_scope.where(card_identifier: four_digits).to_a
        return nil if matches.empty?
        if matches.size > 1
          raise AmbiguousAccountError, "Multiple accounts match card ending in #{four_digits}."
        end

        matches.first
      end

      def resolve_by_institution(institution_name)
        target = institution_name.to_s.strip.downcase
        return nil if target.blank?

        matches = writable_accounts_scope
          .where("LOWER(TRIM(accounts.institution_name)) = ?", target)
          .to_a

        if matches.empty?
          issuer_codes = BankCatalog.all.select do |meta|
            meta[:code] == target ||
              meta[:short_name].downcase == target ||
              meta[:name].downcase == target
          end.map { |meta| meta[:code] }

          if issuer_codes.any?
            matches = writable_accounts_scope
              .joins("INNER JOIN credit_cards ON credit_cards.id = accounts.accountable_id AND accounts.accountable_type = 'CreditCard'")
              .where(credit_cards: { issuer_code: issuer_codes })
              .to_a
          end
        end

        return nil if matches.empty?
        if matches.size > 1
          raise AmbiguousAccountError, "Multiple accounts match institution '#{institution_name}'."
        end

        matches.first
      end
  end
end
