# relaton-data-ansi

Bibliographic data repo for ANSI / ASC X9 documents. See `README.adoc`.

- `crawler.rb` downloads the Approved/Proposed ANS PDFs (via the latest
  Internet Archive capture when share.ansi.org's Cloudflare challenge blocks a
  script) and the X9 Program of Work PDF, extracts the ASC X9 rows, merges
  `curated/*.yaml`, and writes `data/`, `provenance/sources.json`,
  `provenance/records.json` and `index-v2.yaml`.
- `check_data.rb [GLOB]` round-trips every record through
  `Relaton::Bib::Item`. Read files with `encoding: "UTF-8"`.
- Requires `pdftotext` and `pdfinfo` (poppler-utils).
- Raw downloads are cached only in a temporary directory; provenance carries
  the URLs, capture timestamps, SHA-256 and per-record row text. Never commit
  source PDFs.
- `curated/` holds gap records absent from the official lists;
  `curated/provenance.json` must have an entry for every curated record id.
- Test: `bundle exec rake` (rspec). Specs never contact ANSI, the Internet
  Archive or X9.
