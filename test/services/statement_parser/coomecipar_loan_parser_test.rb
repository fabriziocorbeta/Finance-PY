require "test_helper"

module StatementParser
  class CoomeciparLoanParserTest < ActiveSupport::TestCase
    SAMPLE_OCR = <<~TEXT
      00131131-002-4
      Saldo: Gs. 8,224,238
      9.9 Capital: Gs. 10,000,000
      EXRTRACTOS DE PRESTAMOS
      Cuota Concepto Vencimiento Fecha Pago Amortización Interés (Gs.) Mora (Gs.) Seguro (Gs.) Multa (Gs.) I.V.A
      0 PAGO REALIZADO 20/10/2026 25/10/2026 555,556 48,822 0 0 0 0
      0 PAGO REALIZADO 20/11/2026 15/11/2026 555,556 53,795 0 0 0 0
      0 PAGO REALIZADO 20/12/2026 15/11/2026 40,649 0 0 0 0 0
      0 PAGO REALIZADO 20/12/2026 30/11/2026 514,907 35,999 0 0 0 0
      0 PAGO REALIZADO 20/01/2027 30/11/2026 109,094 0 0 0 0 0
      Totales: 1,775,762 138,616 0 0 0 0
    TEXT

    test "parses all 5 Coomecipar loan payment rows accurately and skips totals" do
      parser = CoomeciparLoanParser.new(SAMPLE_OCR)
      assert parser.applicable?

      rows = parser.parse
      assert_equal 5, rows.size

      assert_equal Date.new(2026, 10, 25), rows[0].date
      assert_equal Date.new(2026, 10, 20), rows[0].due_date
      assert_equal 55_555_600, rows[0].principal_cents
      assert_equal 4_882_200, rows[0].interest_cents
      assert_equal "loan_payment", rows[0].statement_type

      total_principal_gs = rows.sum { |r| r.principal_cents / 100 }
      total_interest_gs = rows.sum { |r| r.interest_cents / 100 }
      assert_equal 1_775_762, total_principal_gs
      assert_equal 138_616, total_interest_gs
    end
  end
end
