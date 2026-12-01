module StatementParser
  class ParsedTransaction
    attr_reader :date, :description, :amount_cents, :currency, :transaction_type, :balance_cents,
                :principal_cents, :interest_cents, :due_date, :statement_type

    def initialize(attrs)
      data = attrs.is_a?(Hash) ? attrs.transform_keys(&:to_sym) : attrs.to_h
      @date             = parse_date(data[:date])
      @description      = data[:description].to_s.strip
      @amount_present   = numeric?(data[:amount_cents])
      @amount_cents     = data[:amount_cents].to_i
      @currency         = parse_currency(data[:currency])
      @transaction_type = data[:transaction_type]&.to_sym || :unknown
      @balance_cents    = data[:balance_cents]&.to_i
      @principal_cents  = numeric?(data[:principal_cents]) ? data[:principal_cents].to_i : nil
      @interest_cents   = numeric?(data[:interest_cents]) ? data[:interest_cents].to_i : nil
      @due_date         = parse_date(data[:due_date])
      @statement_type   = data[:statement_type].presence&.to_s
    end

    def debit?        = transaction_type == :debit
    def credit?       = transaction_type == :credit
    def loan_payment? = statement_type == "loan_payment" || principal_cents.present?

    # A row is safe to import only when it has a real date, a currency code
    # the app actually understands, a description (Entry#name is a required
    # presence validation), and an amount that was actually present and
    # numeric in the AI output -- not silently coerced from nil/garbage via
    # #to_i, which would otherwise produce a fabricated $0.00 entry. Rows
    # failing this (malformed AI output, a currency the Money gem doesn't
    # recognize) are skipped rather than silently stored with garbage/nil
    # values -- see StatementImportsController#confirm.
    def valid?
      date.present? && currency.present? && description.present? && @amount_present
    end

    def to_h
      base = {
        date:             date&.iso8601,
        description:      description,
        amount_cents:     amount_cents,
        currency:         currency,
        transaction_type: transaction_type.to_s,
        balance_cents:    balance_cents
      }
      base[:principal_cents] = principal_cents if principal_cents
      base[:interest_cents]  = interest_cents  if interest_cents
      base[:due_date]        = due_date.iso8601 if due_date
      base[:statement_type]  = statement_type  if statement_type
      base
    end

    private

      # True only when `value` was actually present and numeric in the raw
      # AI output -- distinct from `.to_i`, which silently turns nil or a
      # garbage string into 0.
      def numeric?(value)
        return false if value.nil?
        Float(value)
        true
      rescue ArgumentError, TypeError
        false
      end

      def parse_date(value)
        return nil if value.nil?
        value.is_a?(Date) ? value : Date.parse(value.to_s)
      rescue ArgumentError, TypeError
        nil
      end

      # Normalizes to an uppercase 3-letter code and validates it against the
      # Money gem's known currencies (same pattern as
      # CurrencyNormalizable#parse_currency / Import::Row#currency), so a
      # hallucinated or malformed currency ("Guaranies", "XXX", nil) becomes
      # nil instead of silently flowing into Entry#currency.
      def parse_currency(value)
        code = value.presence&.to_s&.strip&.upcase || "PYG"
        return nil unless code.match?(/\A[A-Z]{3}\z/)
        Money::Currency.new(code)
        code
      rescue Money::Currency::UnknownCurrencyError
        nil
      end
  end
end
