module StatementParser
  class ClaudeParser
    SYSTEM_PROMPT = <<~PROMPT.freeze
      You are a financial data extractor for Paraguayan bank and loan statements.
      Extract ALL transactions or loan payments. Return ONLY a valid JSON array, no markdown or extra text.

      Each object:
      - "date": "YYYY-MM-DD" (for loan statements with "Fecha Pago" and "Vencimiento", use "Fecha Pago"; fall back to "Vencimiento" only if "Fecha Pago" is absent)
      - "description": string (preserve original, e.g. Concepto / description)
      - "amount_cents": integer (negative=debit/payment, positive=credit; PYG: multiply by 100, e.g. 150,000 Gs = 15000000; for loan statements use negative Amortización/principal amount)
      - "currency": "PYG" (or detected)
      - "transaction_type": "debit" or "credit"
      - "balance_cents": integer or null
      - "principal_cents": integer or null (for loan statements: positive minor units of Amortización / capital paid)
      - "interest_cents": integer or null (for loan statements: positive minor units of Interés + Mora + Seguro + Multa + IVA)
      - "due_date": "YYYY-MM-DD" or null (for loan statements: Vencimiento date if present)
      - "statement_type": "loan_payment" or null (set "loan_payment" when extracting from a loan payment extract / extracto de préstamo)

      Skip headers, "Totales:" summary rows, and page footers.
    PROMPT

    MODEL = "claude-sonnet-4-6"

    def initialize(text, bank_name: nil)
      @text      = text
      @bank_name = bank_name
    end

    def parse
      raw_text = if ENV["ANTHROPIC_API_KEY"].present? && defined?(Anthropic::Client)
        call_anthropic
      else
        call_openai_compatible
      end

      cleaned = strip_markdown_fences(raw_text.to_s)
      transactions = JSON.parse(cleaned)
      raise ExtractionError, "Expected array, got #{transactions.class}" unless transactions.is_a?(Array)
      transactions.map { |t| ParsedTransaction.new(t) }
    rescue JSON::ParserError => e
      raise ExtractionError, "AI returned invalid JSON: #{e.message}"
    end

    private

      def call_openai_compatible
        token = ENV["OPENAI_ACCESS_TOKEN"].presence || Setting.openai_access_token.presence
        raise ExtractionError, "No LLM API key configured (OPENAI_ACCESS_TOKEN)" if token.blank?

        uri_base = ENV["OPENAI_URI_BASE"].presence || Setting.openai_uri_base.presence
        model = ENV["OPENAI_MODEL"].presence || Setting.openai_model.presence || "gpt-4o-mini"

        client_opts = { access_token: token, request_timeout: 60 }
        client_opts[:uri_base] = uri_base if uri_base.present?

        client = ::OpenAI::Client.new(**client_opts)
        response = client.chat(
          parameters: {
            model: model,
            temperature: 0,
            max_tokens: 4096,
            messages: [
              { role: "system", content: SYSTEM_PROMPT },
              { role: "user", content: user_prompt }
            ]
          }
        )

        content = response.dig("choices", 0, "message", "content")
        raise ExtractionError, "Empty response from LLM" if content.blank?
        content
      end

      def call_anthropic
        client = Anthropic::Client.new(api_key: ENV.fetch("ANTHROPIC_API_KEY"))
        response = client.messages(
          model:      MODEL,
          max_tokens: 8192,
          system:     SYSTEM_PROMPT,
          messages:   [ { role: "user", content: user_prompt } ]
        )
        response.content.first.text
      end

      def strip_markdown_fences(text)
        stripped = text.strip
        if stripped.start_with?("```")
          stripped = stripped.sub(/\A```(?:json)?\s*/i, "").sub(/\s*```\z/, "")
        end
        stripped
      end

      def user_prompt
        parts = @bank_name.present? ? [ "Bank: #{@bank_name}" ] : []
        parts << "Statement:\n\n#{@text}"
        parts.join("\n")
      end
  end
end
