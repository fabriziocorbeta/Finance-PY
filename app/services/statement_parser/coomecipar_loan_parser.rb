module StatementParser
  # Deterministic, sub-second parser for Coomecipar "EXTRACTOS DE PRESTAMOS" PDFs.
  # Groups installments paid on the same Fecha Pago into a single unified
  # payment entry carrying total principal (Amortización) and total interest.
  class CoomeciparLoanParser
    ROW_REGEX = /^\s*(\d+)\s+([A-ZÁÉÍÓÚÑ0-9 \/\.\-]+?)\s+(\d{2}\/\d{2}\/\d{4})\s+(\d{2}\/\d{2}\/\d{4})\s+([\d.,]+)\s+([\d.,]+)\s+([\d.,]+)\s+([\d.,]+)\s+([\d.,]+)\s+([\d.,]+)\s*$/i

    def initialize(text)
      @text = text.to_s
    end

    def applicable?
      @text.match?(/EXR?TRACTOS?\s+DE\s+PRESTAMOS/i) && @text.match?(/Amortizaci[oó]n/i)
    end

    def parse
      return [] unless applicable?

      grouped = {}

      @text.each_line do |line|
        match = line.match(ROW_REGEX)
        next unless match

        _cuota, concepto, vencimiento_str, fecha_pago_str, amort_str, interes_str, mora_str, seguro_str, multa_str, iva_str = match.captures

        principal_gs = parse_gs(amort_str)
        interest_gs = parse_gs(interes_str) + parse_gs(mora_str) + parse_gs(seguro_str) + parse_gs(multa_str) + parse_gs(iva_str)
        due_date = parse_dmy(vencimiento_str)
        paid_date = parse_dmy(fecha_pago_str) || due_date
        next unless paid_date

        bucket = (grouped[paid_date] ||= {
          description: concepto.strip,
          principal_gs: 0,
          interest_gs: 0,
          due_date: due_date
        })
        bucket[:principal_gs] += principal_gs
        bucket[:interest_gs] += interest_gs
      end

      grouped.sort_by { |date, _| date }.map do |paid_date, data|
        ParsedTransaction.new(
          date: paid_date.iso8601,
          description: data[:description],
          amount_cents: -(data[:principal_gs] * 100),
          currency: "PYG",
          transaction_type: :debit,
          balance_cents: nil,
          principal_cents: data[:principal_gs] * 100,
          interest_cents: data[:interest_gs] * 100,
          due_date: data[:due_date]&.iso8601,
          statement_type: "loan_payment"
        )
      end
    end

    private

      def parse_gs(str)
        str.to_s.gsub(/[.,\s]/, "").to_i
      end

      def parse_dmy(str)
        Date.strptime(str.strip, "%d/%m/%Y")
      rescue ArgumentError
        nil
      end
  end
end
