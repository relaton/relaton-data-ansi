# frozen_string_literal: true

module AnsiData
  # Parses ASC X9's "Program of Work" PDF section 5.2, the list of standards,
  # supporting documents and reports maintained by X9. Each item is a
  # numbered entry such as:
  #
  #   9. X9 TG-10 Signature Guarantee Guideline
  #   11. X9 TR 100-20XX Organization of Standards for Paper and Image-Based
  #       Check Payments ...
  #
  # The POW gives no per-item approval status; items listed here are recorded
  # with status stage "active" / substage "program-of-work" (the PDF describes
  # the list as documents "maintained by X9").
  class PowParser
    HEADER_RE = /\A(?:January \d{1,2}, \d{4}|www\.x9\.org Copyright)/
    ITEM_RE = /\A(\d+)\.\s*(.*)\z/
    YEAR_RE = /(?<![0-9A-Za-z])((?:19|20)\d{2})(?![0-9A-Za-z])/
    PAREN_RE = /\((?:[RS][0-9Xx]*|R20XX|S20XX)\)/
    YEAR_LIKE_RE = /\A(?:19|20)\d{2}\z/
    ISO_TOKEN_RE = /\A\d/

    def self.parse(path)
      parse_lines(PdfText.lines(path, columns: false))
    end

    def self.parse_lines(lines)
      new(lines).parse
    end

    def self.metadata(path)
      metadata_lines(PdfText.lines(path, columns: false))
    end

    def self.metadata_lines(lines)
      text = lines.map(&:last).join(" ")
      date = text[/\b(January \d{1,2}, \d{4})\b/, 1]
      version = text[/\b(Rev-[0-9.]+)\b/, 1]
      { document_date: date, version: version }
    end

    def initialize(lines)
      @lines = lines
    end

    def parse
      items = extract_items
      items.map.with_index(1) do |item, index|
        designation, title = split_designation_title(item[:text])
        build_item(item, designation, title, index)
      end
    end

    private

    def extract_items
      in_section = false
      current = nil
      items = []
      @lines.each do |page, line|
        if line == "5.2 List of X9 Standards, Documents and Reports"
          in_section = true
          next
        end
        break if in_section && line.start_with?("6.0 X9A Subcommittee")
        next unless in_section
        next if HEADER_RE.match?(line) || line.start_with?("5.2 ")

        if (match = line.match(ITEM_RE))
          items << current if current
          current = { number: match[1].to_i, page: page, text: match[2].strip }
        elsif current
          current[:text] = "#{current[:text]} #{line}".strip
        end
      end
      items << current if current
      validate_items!(items)
      items
    end

    def validate_items!(items)
      numbers = items.map { |i| i[:number] }
      expected = (1..items.length).to_a
      return if numbers == expected

      raise "POW section 5.2: expected items 1..#{items.length}, got #{numbers.inspect}"
    end

    def split_designation_title(text)
      text = text
        .gsub(/\s+/, " ")
        .sub(/\s*See section 12\.2.*\z/, "")
        .strip
      tokens = text.split(" ")
      designation_tokens, rest = take_designation(tokens)
      designation = designation_tokens.join(" ")
      title = rest.join(" ")
      title = title.sub(/\A-\s*/, "").strip
      [designation, title]
    end

    def take_designation(tokens)
      designation = []
      i = 0
      first = tokens[0].to_s
      if first == "X9"
        designation << tokens[i]
        i += 1
        if i < tokens.length && tokens[i] == "TR"
          designation << tokens[i]
          i += 1
          designation << tokens[i] if i < tokens.length
          i += 1
        elsif i < tokens.length && tokens[i].to_s.match?(/\ATG-?\d/)
          designation << tokens[i]
          i += 1
        end
      elsif first.match?(/\ATR-\d+/)
        designation << tokens[i]
        i += 1
      elsif first == "TR"
        designation << tokens[i]
        i += 1
        designation << tokens[i] if i < tokens.length
        i += 1
      elsif first.match?(/\ASD\d+/)
        designation << tokens[i]
        i += 1
      elsif first.match?(/\AX9\./)
        designation << tokens[i]
        i += 1
      else
        designation << first
        i += 1
        return [designation, tokens[i..] || []]
      end

      while i < tokens.length
        token = tokens[i]
        if PAREN_RE.match?(token) || token.match?(/\A\(R[0-9Xx]+\)\z/) ||
           token.match?(/\A\(S[0-9Xx]+\)\z/)
          designation << token
          i += 1
        elsif token.match?(/\A\([RS][^)]*\)\/ISO\z/)
          designation << token
          i += 1
          if i < tokens.length && ISO_TOKEN_RE.match?(tokens[i])
            designation << tokens[i]
            i += 1
          end
        elsif token.start_with?("/ISO") || token.start_with?("/")
          designation << token
          i += 1
          if i < tokens.length && ISO_TOKEN_RE.match?(tokens[i])
            designation << tokens[i]
            i += 1
          end
        elsif designation.last.end_with?("/ISO") && ISO_TOKEN_RE.match?(token)
          designation << token
          i += 1
        else
          break
        end
      end
      [designation, tokens[i..] || []]
    end

    def build_item(item, designation, title, index)
      raise "POW item #{item[:number]}: empty title for #{designation.inspect}" if title.empty?

      {
        source: :pow,
        page: item[:page],
        item_number: item[:number],
        row: index,
        designation: designation,
        title: title,
        type: pow_type(designation),
        published_year: year_from(designation),
        row_text: item[:text],
      }
    end

    def pow_type(designation)
      case designation
      when /\AX9\./ then :standard
      when /\A(?:X9\s+TR|TR[-\s])/ then :techreport
      else :document
      end
    end

    def year_from(designation)
      designation.gsub(/\([^)]*\)/, "").scan(YEAR_RE).flatten.first
    end
  end
end
