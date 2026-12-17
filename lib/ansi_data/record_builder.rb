# frozen_string_literal: true

require "relaton"
require "yaml"

module AnsiData
  # Turns parsed source rows into canonical Relaton YAML records plus a
  # per-record provenance index. Every record is generated through
  # Relaton::Bib::Item so check_data.rb's round-trip contract holds.
  class RecordBuilder
    SCHEMA_VERSION = "v1.5.6"
    X9_ORGANIZATION = {
      "uri" => [{ "content" => "https://x9.org/" }],
      "name" => [{
        "language" => "en",
        "script" => "Latn",
        "content" => "Accredited Standards Committee X9, Inc.",
      }],
      "abbreviation" => { "content" => "ASC X9" },
    }.freeze

    STATUS_SUBSTAGES = {
      "New Project Initiated" => "new-project-initiated",
      "Public Review Open" => "public-review-open",
      "Public Review Completed" => "public-review-completed",
    }.freeze

    ACTION_SUBSTAGES = {
      "reaffirmation" => "reaffirmation",
      "reaffirm" => "reaffirmation",
      "revision" => "revision",
      "stabilized maintenance" => "stabilized-maintenance",
      "new standard" => "new-standard",
      "withdrawal" => "withdrawal",
      "identical national adoption" => "identical-national-adoption",
      "national adoption" => "national-adoption",
    }.freeze

    def initialize(sources:)
      @sources = sources
      @used_ids = {}
      @used_slugs = {}
    end

    # @return [Hash] { records: [...], provenance: {...}, skipped_index_ids: [...] }
    def build(approved:, proposed:, pow:, curated:)
      entries = []
      approved.each { |row| entries << build_ans_record(row, @sources.fetch(:approved), :approved) }
      proposed.each { |row| entries << build_ans_record(row, @sources.fetch(:proposed), :proposed) }
      pow.each { |row| entries << build_pow_record(row, @sources.fetch(:pow)) }
      curated.each { |c| entries << c }

      records = []
      provenance = {}
      entries.each do |entry|
        if entry[:curated]
          id = entry[:id]
          filename = entry[:filename]
          register_curated!(id, filename)
          yaml = entry[:yaml]
        else
          id = unique_id!(base_id(entry[:designation]))
          slug = unique_slug!(base_slug(entry[:designation]))
          filename = "#{slug}.yaml"
          hash = entry[:hash].merge("id" => id)
          yaml = Relaton::Bib::Item.from_hash(hash).to_yaml
        end

        filename = ensure_yaml_extension(filename)
        path = File.join("data", filename)
        records << { id: id, filename: filename, path: path, yaml: yaml }
        provenance[id] = entry[:provenance].merge("file" => path)
      end

      sorted = records.sort_by { |r| r[:filename] }
      sorted_provenance = provenance.sort.to_h
      { records: sorted, provenance: sorted_provenance }
    end

    private

    def build_ans_record(row, source, list_type)
      dates = []
      dates << { "type" => "published", "at" => row[:published_year] } if row[:published_year]
      if list_type == :approved && row[:final_action]
        dates << { "type" => "approved", "at" => row[:final_action] }
      end

      notes = [
        {
          "type" => "provenance",
          "content" => provenance_line(source, "page #{row[:page]}, entry #{row[:row]}", row[:row_text]),
        },
      ]
      notes << { "type" => "action", "content" => row[:action] } if row[:action]
      notes << { "type" => "rights", "content" => Sources::USAGE_NOTE }

      status = { "stage" => { "content" => list_type == :approved ? "approved" : "proposed" } }
      substage = if list_type == :approved
                   action_substage(row[:action])
                 else
                   STATUS_SUBSTAGES[row[:status]]
                 end
      status["substage"] = { "content" => substage } if substage

      hash = {
        "schema_version" => SCHEMA_VERSION,
        "type" => "standard",
        "title" => [title_hash(row[:title])],
        "source" => source_entries(source),
        "docidentifier" => [{
          "content" => row[:designation],
          "type" => "ANSI",
          "primary" => true,
        }],
        "docnumber" => row[:designation].sub(/\A(?:ANSI|BSR)\s+/, ""),
        "date" => dates,
        "contributor" => contributor,
        "language" => ["en"],
        "script" => ["Latn"],
        "status" => status,
        "note" => notes,
        "ext" => { "doctype" => { "content" => "standard" }, "flavor" => "ansi" },
      }

      {
        designation: row[:designation],
        hash: hash,
        provenance: {
          "source_id" => source[:key],
          "source_document" => source[:document_id],
          "source_url" => source[:official_url],
          "retrieval_url" => source[:retrieval_url],
          "retrieved_at" => source[:retrieved_at],
          "document_as_of" => source[:as_of],
          "page" => row[:page],
          "row" => row[:row],
          "locator" => "page #{row[:page]}, X9 entry #{row[:row]}",
          "row_text" => row[:row_text],
          "license_note" => Sources::USAGE_NOTE,
        },
      }
    end

    def build_pow_record(row, source)
      type = row[:type]
      relaton_type, doctype = case type
                              when :standard then ["standard", "standard"]
                              when :techreport then ["techreport", "technical-report"]
                              else ["misc", "document"]
                              end
      dates = []
      dates << { "type" => "published", "at" => row[:published_year] } if row[:published_year]

      notes = [
        {
          "type" => "provenance",
          "content" => provenance_line(
            source,
            "section 5.2, item #{row[:item_number]}, page #{row[:page]}",
            row[:row_text]
          ),
        },
        { "type" => "rights", "content" => Sources::USAGE_NOTE },
      ]

      hash = {
        "schema_version" => SCHEMA_VERSION,
        "type" => relaton_type,
        "title" => [title_hash(row[:title])],
        "source" => source_entries(source),
        "docidentifier" => [{
          "content" => row[:designation],
          "type" => "ANSI",
          "primary" => true,
        }],
        "date" => dates,
        "contributor" => contributor,
        "language" => ["en"],
        "script" => ["Latn"],
        "status" => {
          "stage" => { "content" => "active" },
          "substage" => { "content" => "program-of-work" },
        },
        "note" => notes,
        "ext" => { "doctype" => { "content" => doctype }, "flavor" => "ansi" },
      }

      {
        designation: row[:designation],
        hash: hash,
        provenance: {
          "source_id" => source[:key],
          "source_document" => source[:document_id],
          "source_url" => source[:official_url],
          "retrieval_url" => source[:retrieval_url],
          "retrieved_at" => source[:retrieved_at],
          "document_as_of" => source[:as_of],
          "section" => "5.2",
          "page" => row[:page],
          "row" => row[:item_number],
          "locator" => "section 5.2, item #{row[:item_number]}, page #{row[:page]}",
          "row_text" => row[:row_text],
          "license_note" => Sources::USAGE_NOTE,
        },
      }
    end

    def source_entries(source)
      entries = [{ "type" => "pdf", "content" => source[:official_url] }]
      if source[:retrieval_url] && source[:retrieval_url] != source[:official_url]
        entries << { "type" => "archive", "content" => source[:retrieval_url] }
      end
      entries
    end

    def title_hash(title)
      { "language" => "en", "script" => "Latn", "content" => title }
    end

    def contributor
      [{
        "role" => [{ "type" => "publisher" }],
        "organization" => X9_ORGANIZATION,
      }]
    end

    def provenance_line(source, locator, row_text)
      "#{source[:document_id]} (as of #{source[:as_of]}), #{locator}: #{row_text}"
    end

    def action_substage(action)
      return nil unless action

      down = action.downcase
      ACTION_SUBSTAGES.each do |prefix, value|
        return value if down.start_with?(prefix)
      end
      action.downcase.gsub(/[^a-z0-9]+/, "-").sub(/\A-+|-+\z/, "")
    end

    def base_id(designation)
      designation.upcase.gsub(/[^A-Z0-9]/, "")
    end

    def base_slug(designation)
      designation.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-+|-+\z/, "")
    end

    def unique_id!(base)
      id = base
      n = 2
      while @used_ids.key?(id)
        id = "#{base}-#{n}"
        n += 1
      end
      @used_ids[id] = true
      id
    end

    def unique_slug!(base)
      slug = base
      n = 2
      while @used_slugs.key?(slug)
        slug = "#{base}-#{n}"
        n += 1
      end
      @used_slugs[slug] = true
      slug
    end

    def register_curated!(id, filename)
      raise "curated record duplicates id #{id}" if @used_ids.key?(id)

      @used_ids[id] = true
      slug = filename.sub(/\.ya?ml\z/, "")
      raise "curated record duplicates file #{filename}" if @used_slugs.key?(slug)

      @used_slugs[slug] = true
    end

    def ensure_yaml_extension(filename)
      filename.end_with?(".yaml", ".yml") ? filename : "#{filename}.yaml"
    end
  end
end
