# frozen_string_literal: true

require "pubid/ansi"
require "yaml"

module AnsiData
  # Builds the pubid-backed index-v2 for records whose primary ANSI
  # designation Pubid::Ansi can parse. Proposed BSR designations, placeholder
  # years (202x/20XX) and compound joint designations are skipped, like the
  # unparseable ids in relaton-data-sae.
  module IndexBuilder
    module_function

    def build(records)
      rows = []
      skipped = []
      records.each do |record|
        hash = YAML.load(record[:yaml])
        primary = Array(hash["docidentifier"]).find { |d| d["primary"] } ||
                  Array(hash["docidentifier"]).first
        unless primary
          skipped << record[:id]
          next
        end
        begin
          pubid = Pubid::Ansi::Identifier.parse(primary["content"].to_s)
          rows << { id: pubid.to_hash, file: record[:path] }
        rescue StandardError
          skipped << record[:id]
        end
      end
      rows.sort_by! { |row| [row[:id]["number"].to_s, row[:id]["part"].to_s, row[:id]["year"].to_s, row[:file]] }
      [rows, skipped]
    end

    def yaml(rows)
      return nil if rows.empty?

      YAML.dump(rows)
    end
  end
end
