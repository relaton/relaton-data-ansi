# frozen_string_literal: true

# Crawler / extraction entry point for relaton-data-ansi.
#
#   bundle exec ruby crawler.rb
#   bundle exec ruby crawler.rb --approved PATH --proposed PATH --pow PATH
#
# Downloads the ANSI Approved/Proposed ANS lists (via the Internet Archive
# when share.ansi.org's Cloudflare challenge rejects a script) and the ASC X9
# Program of Work PDF, extracts the ASC X9 entries, merges curated gap records
# from curated/, and writes:
#   data/*.yaml              one Relaton record per X9 document
#   provenance/sources.json  source URLs, captures, hashes, counts
#   provenance/records.json  per-record source document/page/row/row text
#   index-v2.yaml            pubid-backed index of parseable primary ids

$LOAD_PATH.unshift(File.expand_path("lib", __dir__))

require "ansi_data"
require "date"
require "fileutils"
require "json"
require "optparse"
require "tmpdir"

options = {}
OptionParser.new do |parser|
  parser.on("--approved PATH", "Use a local Approved ANS PDF") { |v| options[:approved] = v }
  parser.on("--proposed PATH", "Use a local Proposed ANS PDF") { |v| options[:proposed] = v }
  parser.on("--pow PATH", "Use a local X9 Program of Work PDF") { |v| options[:pow] = v }
end.parse!

def source_metadata(fetched, document_id:, title:, as_of:, page_count:)
  {
    key: fetched[:key],
    document_id: document_id,
    title: title,
    official_url: fetched[:official_url],
    retrieval_url: fetched[:retrieval_url],
    capture_timestamp: fetched[:capture_timestamp],
    retrieved_at: fetched[:retrieved_at],
    as_of: as_of,
    sha256: fetched[:sha256],
    bytes: fetched[:bytes],
    page_count: page_count,
    license_note: AnsiData::Sources::USAGE_NOTE,
  }
end

run_at = Time.now.utc.iso8601

Dir.mktmpdir("ansi-data-") do |tmpdir|
  fetcher = AnsiData::Fetcher.new(File.join(tmpdir, "sources"))

  fetched_approved = fetcher.fetch_ans_list(
    "approved-ans", AnsiData::Sources::APPROVED_URL, local_path: options[:approved]
  )
  fetched_proposed = fetcher.fetch_ans_list(
    "proposed-ans", AnsiData::Sources::PROPOSED_URL, local_path: options[:proposed]
  )
  fetched_pow = fetcher.fetch_pow(AnsiData::Sources::POW_URL, local_path: options[:pow])

  approved_lines = AnsiData::PdfText.lines(fetched_approved[:path], columns: true)
  approved_as_of = AnsiData::AnsListParser.as_of_lines(approved_lines)
  approved_info = AnsiData::PdfText.info(fetched_approved[:path])
  proposed_lines = AnsiData::PdfText.lines(fetched_proposed[:path], columns: true)
  proposed_as_of = AnsiData::AnsListParser.as_of_lines(proposed_lines)
  proposed_info = AnsiData::PdfText.info(fetched_proposed[:path])
  pow_lines = AnsiData::PdfText.lines(fetched_pow[:path], columns: false)
  pow_meta = AnsiData::PowParser.metadata_lines(pow_lines)
  pow_as_of = pow_meta[:document_date] ? Date.strptime(pow_meta[:document_date], "%B %d, %Y").iso8601 : nil
  pow_info = AnsiData::PdfText.info(fetched_pow[:path])

  sources = {
    approved: source_metadata(
      fetched_approved,
      document_id: approved_info["Title"] || "Approved ANS",
      title: "Approved American National Standards",
      as_of: approved_as_of,
      page_count: approved_info["page_count"]
    ),
    proposed: source_metadata(
      fetched_proposed,
      document_id: proposed_info["Title"] || "Proposed ANS",
      title: "Proposed American National Standards",
      as_of: proposed_as_of,
      page_count: proposed_info["page_count"]
    ),
    pow: source_metadata(
      fetched_pow,
      document_id: "ASC X9 Program of Work #{pow_meta[:version]}".strip,
      title: "ASC X9 Program of Work",
      as_of: pow_as_of,
      page_count: pow_info["page_count"]
    ),
  }

  approved = AnsiData::AnsListParser.parse_lines(approved_lines, list_type: :approved)
  proposed = AnsiData::AnsListParser.parse_lines(proposed_lines, list_type: :proposed)
  pow = AnsiData::PowParser.parse_lines(pow_lines)
  curated = AnsiData::Curated.load

  builder = AnsiData::RecordBuilder.new(sources: sources)
  result = builder.build(approved: approved, proposed: proposed, pow: pow, curated: curated)

  previous_paths = []
  if File.exist?("provenance/records.json")
    previous = JSON.parse(File.read("provenance/records.json"))
    previous_paths = previous.values.map { |v| v["file"] }.compact
  end

  FileUtils.mkdir_p("data")
  FileUtils.mkdir_p("provenance")

  new_paths = result[:records].map { |r| r[:path] }
  result[:records].each { |record| File.write(record[:path], record[:yaml]) }

  # Prune only files this crawler previously recorded as generated and that
  # are no longer emitted. Hand-maintained files are never touched.
  previous_paths.each do |path|
    next if new_paths.include?(path)
    next unless path.start_with?("data/") && File.exist?(path)

    File.delete(path)
  end

  rows, skipped = AnsiData::IndexBuilder.build(result[:records])
  if rows.any?
    File.write("index-v2.yaml", AnsiData::IndexBuilder.yaml(rows))
  elsif File.exist?("index-v2.yaml")
    File.delete("index-v2.yaml")
  end

  File.write(
    "provenance/records.json",
    "#{JSON.pretty_generate(result[:provenance])}\n"
  )

  source_summary = {
    metadata: {
      repository: "relaton/relaton-data-ansi",
      generator: "bundle exec ruby crawler.rb",
      retrieved_at: run_at,
      license_note: AnsiData::Sources::USAGE_NOTE,
    },
    sources: {
      "approved-ans" => sources[:approved].merge(parsed_x9_entries: approved.length),
      "proposed-ans" => sources[:proposed].merge(parsed_x9_entries: proposed.length),
      "x9-pow" => sources[:pow].merge(parsed_x9_items: pow.length),
    },
    curated_sources: {
      "ANSI X9.62-2005" => {
        url: AnsiData::Sources::X962_WEBSTORE_ARCHIVE,
        replacement_source: AnsiData::Sources::X9142_PRESS_RELEASE,
        note: "Curated gap record; not present in the current ANSI list snapshots.",
      },
    },
    counts: {
      approved: approved.length,
      proposed: proposed.length,
      pow: pow.length,
      curated: curated.length,
      total: result[:records].length,
      indexed: rows.length,
      unindexed: skipped.length,
    },
  }
  File.write(
    "provenance/sources.json",
    "#{JSON.pretty_generate(source_summary)}\n"
  )

  puts "Approved ANS entries: #{approved.length}"
  puts "Proposed ANS entries: #{proposed.length}"
  puts "POW section 5.2 items: #{pow.length}"
  puts "Curated records: #{curated.length}"
  puts "Total records: #{result[:records].length} (indexed #{rows.length}, unindexed #{skipped.length})"
end
