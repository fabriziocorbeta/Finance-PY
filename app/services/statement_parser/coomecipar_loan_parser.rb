module StatementParser
  # Deterministic, sub-second parser for Coomecipar "EXTRACTOS DE PRESTAMOS" PDFs.
  # Matches rows of the form:
  #   <cuota> <concepto> <dd/mm/yyyy vencimiento> <dd/mm/yyyy fecha_pago> <amortizacion> <interes> <mora> <seguro> <multa> <iva>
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

      rows = []
      @text.each_line do |line|
        match = line.match(ROW_REGEX)
        next unless match

        _cuota, concepto, vencimiento_str, fecha_pago_str, amort_str, interes_str, mora_str, seguro_str, multa_str, iva_str = match.captures

        principal_gs = parse_gs(amort_str)
        interest_gs = parse_gs(interes_str) + parse_gs(mora_str) + parse_gs(seguro_str) + parse_gs(multa_str) + parse_gs(iva_str)
        due_date = parse_dmy(vencimiento_str)
        paid_date = parse_dmy(fecha_pago_str) || due_date
        next unless paid_date

        rows << ParsedTransaction.new(
          date: paid_date.iso8601,
          description: concepto.strip,
          amount_cents: -(principal_gs * 100),
          currency: "PYG",
          transaction_type: :debit,
          balance_cents: nil,
          principal_cents: principal_gs * 100,
          interest_cents: interest_gs * 100,
          due_date: due_date&.iso8601,
          statement_type: "loan_payment"
        )
      end

      rows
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
