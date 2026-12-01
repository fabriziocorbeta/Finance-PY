class StatementParseJob < ApplicationJob
  queue_as :default

  def perform(statement_import_id)
    import = StatementImport.find(statement_import_id)
    return if import.completed? || import.processing?

    import.update!(status: :processing)

    unless import.source_file.attached?
      raise StatementParser::ExtractionError, "No file attached to import"
    end

    content_type = import.source_file.content_type
    unless content_type == "application/pdf"
      raise StatementParser::ExtractionError, "Unsupported file type: #{content_type}"
    end

    file_bytes = import.source_file.download
    extractor = StatementParser::PdfExtractor.new(file_bytes)

    # E5: daily PDF-page quota (see UsageQuota), checked with a cheap local
    # page count before the real extraction + LLM parse below.
    page_count = extractor.page_count
    if UsageQuota.pdf_quota_exceeded?(import.family, additional_pages: page_count)
      raise StatementParser::ExtractionError, I18n.t("imports.pdf_import.pdf_quota_exceeded")
    end

    text = extractor.extract
    UsageQuota.record_pdf_pages!(import.family, page_count)

    # Fast deterministic path for Coomecipar loan extracts (< 50ms, zero LLM latency)
    coomecipar_parser = StatementParser::CoomeciparLoanParser.new(text)
    transactions = if coomecipar_parser.applicable?
      parsed = coomecipar_parser.parse
      parsed.any? ? parsed : StatementParser::ClaudeParser.new(text, bank_name: import.bank_name).parse
    else
      StatementParser::ClaudeParser.new(text, bank_name: import.bank_name).parse
    end

    import.update!(
      status:           :review,
      raw_transactions: transactions.map(&:to_h),
      parsed_count:     transactions.length
    )
  rescue ActiveRecord::RecordNotFound
    # Import deleted before job ran — nothing to do
  rescue StandardError => e
    import&.update!(status: :failed, error_message: e.message)
  end
end
