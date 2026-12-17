# frozen_string_literal: true

require "json"
require "yaml"

module AnsiData
  # Loads hand-curated records kept under curated/ for documents that official
  # ANSI/X9 lists do not cover (ANSI X9.62-2005). Each curated YAML file uses
  # the same Relaton schema; curated/provenance.json carries its provenance.
  module Curated
    module_function

    def load(dir = File.expand_path("../../curated", __dir__))
      provenance_path = File.join(dir, "provenance.json")
      provenance = File.exist?(provenance_path) ? JSON.parse(File.read(provenance_path)) : {}
      Dir[File.join(dir, "*.{yaml,yml}")].sort.map do |path|
        yaml = File.read(path, encoding: "UTF-8")
        hash = YAML.load(yaml)
        id = hash["id"]
        raise "curated record #{path} has no id" if id.nil? || id.empty?

        prov = provenance.fetch(id) do
          raise "curated record #{id} has no provenance entry in #{provenance_path}"
        end
        {
          curated: true,
          id: id,
          filename: File.basename(path),
          yaml: yaml,
          provenance: prov,
        }
      end
    end
  end
end
