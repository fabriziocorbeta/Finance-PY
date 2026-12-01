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

    test "unifies Coomecipar loan payments by Fecha Pago with summed principal and interest" do
      parser = CoomeciparLoanParser.new(SAMPLE_OCR)
      assert parser.applicable?

      rows = parser.parse
      assert_equal 3, rows.size

      assert_equal Date.new(2026, 10, 25), rows[0].date
      assert_equal 55_555_600, rows[0].principal_cents
      assert_equal 4_882_200, rows[0].interest_cents

      assert_equal Date.new(2026, 11, 15), rows[1].date
      assert_equal 59_620_500, rows[1].principal_cents
      assert_equal 5_379_500, rows[1].interest_cents

      assert_equal Date.new(2026, 11, 30), rows[2].date
      assert_equal 62_400_100, rows[2].principal_cents
      assert_equal 3_599_900, rows[2].interest_cents

      assert_equal 1_775_762, rows.sum { |r| r.principal_cents / 100 }
      assert_equal 138_616, rows.sum { |r| r.interest_cents / 100 }
    end
  end
end
