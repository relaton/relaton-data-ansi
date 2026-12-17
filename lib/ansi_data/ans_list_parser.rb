# frozen_string_literal: true

require "date"

module AnsiData
  # Parses the ANSI "Approved American National Standards" and "Proposed
  # American National Standards" PDF lists, returning only ASC X9 entries.
  #
  # Each entry in the list is one bullet starting with "}" and shaped as:
  #
  #   DESIGNATION, Title (action note) PINS: ... | Public Review: ... |
  #     Final Action: ... Approved
  #
  # or, in the Proposed list:
  #
  #   BSR DESIGNATION, Title (action note) PINS: ... | Public Review: ... |
  #     New Project Initiated | Public Review Open | Public Review Completed
  class AnsListParser
    ACTION_WORDS = %w[
      reaffirmation revision stabilized new withdrawal identical national
      reaffirm redesignation consolidation addenda adoption
    ].freeze

    META_START = /(PINS:|Public Review:|Final Action:|New Project Initiated|Public Review Completed|Public Review Open)/
    STATUS_RE = /(Approved|New Project Initiated|Public Review Completed|Public Review Open)/
    X9_DESIGNATION = /\A(?:ANSI X9|BSR\s*\/?\s*X9)/
    DESIGNATION_CONTINUATION = /\A(?:X9|ISO|ANSI|BSR)\s*[A-Za-z0-9.:\/&-]+(?:\s*\([^)]*\))?\z/
    DATE_FORMAT = "%b %d, %Y"
    YEAR_RE = /(?<![0-9A-Za-z])((?:19|20)\d{2})(?![0-9A-Za-z])/

    def self.parse(path, list_type:)
      parse_lines(PdfText.lines(path, columns: true), list_type: list_type)
    end

    def self.parse_lines(lines, list_type:)
      new(lines, list_type).parse
    end

    def self.as_of(path)
      as_of_lines(PdfText.lines(path, columns: true))
    end

    def self.as_of_lines(lines)
      text = lines.map(&:last).join(" ")
      match = text[/reported as of \w+,? ([A-Z][a-z]+ \d{1,2}, \d{4})/, 1]
      return nil unless match

      Date.strptime(match, "%B %d, %Y").iso8601
    rescue ArgumentError
      nil
    end

    def self.parse_date(text)
      Date.strptime(text, DATE_FORMAT).iso8601
    rescue ArgumentError
      begin
        Date.strptime(text, "%B %d, %Y").iso8601
      rescue ArgumentError
        nil
      end
    end

    def initialize(lines, list_type)
      @lines = lines
      @list_type = list_type
    end

    def parse
      entries = split_entries
      out = []
      entries.each do |entry|
        next unless x9_entry?(entry)

        parsed = parse_entry(entry)
        next unless parsed

        parsed[:row] = out.length + 1
        out << parsed
      end
      out
    end

    private

    def split_entries
      current = nil
      result = []
      @lines.each do |page, line|
        if line.start_with?("}")
          result << current if current
          current = { page: page, lines: [] }
          rest = line.sub(/\A\}\s*/, "")
          current[:lines] << rest unless rest.empty?
        elsif current
          current[:lines] << line
        end
      end
      result << current if current
      result
    end

    # Most entries belong to other accredited standards developers; test the
    # leading designation before running the full entry parser over ~15k rows.
    def x9_entry?(entry)
      first = entry[:lines].first.to_s
      X9_DESIGNATION.match?(first)
    end

    def parse_entry(entry)
      text = normalize(entry[:lines].join(" "))
      match = text.match(META_START)
      return nil unless match

      prefix = text[0...match.begin(0)].strip
      meta_text = text[match.begin(0)..].strip
      status_match = meta_text.match(STATUS_RE)
      return nil unless status_match

      status = status_match[1]
      metadata = meta_text[0...status_match.end(0)].strip

      core, action = extract_action(prefix)
      raw_designation, title = split_designation_title(core)
      return nil unless raw_designation && X9_DESIGNATION.match?(raw_designation)

      designation = raw_designation.sub(/\s*\((?:R|S)[^)]*\)\s*\z/, "").strip
      {
        source: @list_type,
        page: entry[:page],
        designation: designation,
        listed_designation: raw_designation,
        title: title,
        action: action,
        status: status,
        pins: extract_date(metadata, "PINS"),
        public_review: extract_date(metadata, "Public Review"),
        final_action: extract_date(metadata, "Final Action"),
        metadata: metadata,
        row_text: "#{prefix} #{metadata}".strip,
        published_year: year_from(designation),
      }
    end

    def normalize(text)
      text = text.gsub(/\s+/, " ").strip
      # A PDF line break after the designation's hyphen leaves "X9.100-10 -2021".
      text.gsub(/(?<![0-9A-Za-z])(X9(?:\.[0-9A-Za-z]+)*(?:-[0-9A-Za-z]+)*) -(?=\d)/) { "#{Regexp.last_match(1)}-" }
    end

    def extract_action(prefix)
      return [prefix, nil] unless prefix.end_with?(")")

      depth = 0
      (prefix.length - 1).downto(0) do |i|
        case prefix[i]
        when ")" then depth += 1
        when "("
          depth -= 1
          next unless depth.zero?

          inner = prefix[(i + 1)..-2]
          first = inner.split.first.to_s.downcase.sub(/[,;:].*\z/, "")
          return [prefix[0...i].strip, inner] if ACTION_WORDS.include?(first)

          return [prefix, nil]
        end
      end
      [prefix, nil]
    end

    def split_designation_title(core)
      parts = core.split(", ")
      return [nil, nil] if parts.empty?

      designation = parts.shift
      while parts.any? && DESIGNATION_CONTINUATION.match?(parts.first)
        designation += ", #{parts.shift}"
      end
      [designation, parts.join(", ")]
    end

    def extract_date(metadata, label)
      value = metadata[/#{Regexp.escape(label)}:\s*([A-Z][a-z]{2} \d{1,2}, \d{4})/, 1]
      value && self.class.parse_date(value)
    end

    def year_from(designation)
      designation = designation.gsub(/\([^)]*\)/, "")
      designation.scan(YEAR_RE).flatten.first
    end
  end
end
