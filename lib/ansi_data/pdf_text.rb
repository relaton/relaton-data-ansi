# frozen_string_literal: true

require "open3"

module AnsiData
  # Extracts text from the source PDFs.
  #
  # pdftotext (poppler-utils) -raw preserves the FileMaker list's content
  # stream order (one record after another), whereas layout mode places the
  # two visual columns side by side. Form feeds delimit pages, so page numbers
  # feed the provenance table.
  module PdfText
    module_function

    # @return [Array<Array(Integer, String)>] [page_number, line_text]
    def lines(path, columns: false)
      _ = columns
      stdout, stderr, status = Open3.capture3(
        "pdftotext", "-raw", "-enc", "UTF-8", path, "-"
      )
      unless status.success?
        raise "pdftotext failed for #{path}: #{stderr.strip}"
      end

      result = []
      stdout.split("\f").each_with_index do |page_text, page_index|
        page_text.each_line do |line|
          text = line.gsub(/\s+/, " ").strip
          result << [page_index + 1, text] unless text.empty?
        end
      end
      result
    rescue Errno::ENOENT
      raise "pdftotext not found; install poppler-utils (brew install poppler / apt-get install poppler-utils)"
    end

    # @return [Hash] PDF metadata (Title etc.) and page count via pdfinfo
    def info(path)
      stdout, stderr, status = Open3.capture3("pdfinfo", path)
      unless status.success?
        raise "pdfinfo failed for #{path}: #{stderr.strip}"
      end

      fields = stdout.each_line.each_with_object({}) do |line, hash|
        key, value = line.split(":", 2)
        next if value.nil?

        hash[key.strip] = value.strip
      end
      {
        "page_count" => fields["Pages"]&.to_i,
        "Title" => fields["Title"],
        "Subject" => fields["Subject"],
        "Creator" => fields["Creator"],
        "CreationDate" => fields["CreationDate"],
      }.compact
    rescue Errno::ENOENT
      raise "pdfinfo not found; install poppler-utils (brew install poppler / apt-get install poppler-utils)"
    end
  end
end
