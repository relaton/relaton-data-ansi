# frozen_string_literal: true

require "json"
require "yaml"

RSpec.describe "dataset" do
  let(:files) { Dir[File.join(ROOT, "data", "*.yaml")].sort }
  let(:records) { files.map { |f| [File.basename(f), YAML.load_file(f)] } }
  let(:provenance) do
    JSON.parse(File.read(File.join(ROOT, "provenance/records.json")))
  end

  it "has records" do
    expect(records).not_to be_empty
  end

  it "has a unique id and a primary ANSI docidentifier for every record" do
    ids = records.map { |_file, rec| rec["id"] }
    expect(ids.uniq).to eq ids
    records.each do |file, rec|
      primary = Array(rec["docidentifier"]).find { |d| d["primary"] }
      expect(primary).not_to be_nil, "no primary docidentifier in #{file}"
      expect(primary["type"]).to eq "ANSI"
      expect(primary["content"]).not_to be_empty
    end
  end

  it "has non-empty title, source URL and status for every record" do
    records.each do |file, rec|
      expect(Array(rec["title"]).map { |t| t["content"] }.join).not_to be_empty, file
      sources = Array(rec["source"]).map { |s| s["content"] }
      expect(sources).not_to be_empty, file
      sources.each do |url|
        expect(url).to match(/\Ahttps?:\/\//), "#{file}: #{url}"
      end
      expect(rec.dig("status", "stage", "content")).not_to be_empty, file
    end
  end

  it "has provenance for every record id and no orphan provenance" do
    ids = records.map { |_file, rec| rec["id"] }.sort
    expect(provenance.keys.sort).to eq ids
    provenance.each_value do |p|
      %w[source_url retrieved_at locator license_note].each do |key|
        expect(p[key]).not_to be_nil, "missing #{key}"
      end
    end
  end

  it "keeps the curated ANSI X9.62-2005 gap record with replacement status" do
    rec = records.find { |_f, r| r["id"] == "ANSIX9622005" }&.last
    expect(rec).not_to be_nil
    expect(rec["docidentifier"].first["content"]).to eq "ANSI X9.62-2005"
    expect(rec.dig("status", "stage", "content")).to eq "superseded"
    expect(rec.dig("status", "substage", "content")).to include "X9.142-2020"
    expect(rec["relation"].first["type"]).to eq "obsoletedBy"
  end
end
