# frozen_string_literal: true

require "cgi"
require "digest"
require "fileutils"
require "json"
require "net/http"
require "time"
require "uri"

module AnsiData
  # Downloads the source PDFs used by extraction.
  #
  # share.ansi.org is behind a Cloudflare challenge that returns HTML 403 to
  # scripts. When the direct download is not a PDF, the latest Internet
  # Archive capture of that exact URL is fetched instead and recorded as the
  # retrieval URL; the official URL stays the document's source URL.
  class Fetcher
    USER_AGENT = "relaton-data-ansi crawler (https://github.com/relaton/relaton-data-ansi)"

    def initialize(dest_dir)
      @dest_dir = dest_dir
      FileUtils.mkdir_p(dest_dir)
    end

    # @return [Hash] source metadata with local path, URLs, hash and size
    def fetch_ans_list(kind, official_url, local_path: nil)
      path = File.join(@dest_dir, "#{kind}.pdf")
      if local_path
        FileUtils.cp(local_path, path)
        retrieval_url = official_url
        capture_timestamp = nil
      else
        response = http_get(official_url)
        if pdf?(response)
          File.binwrite(path, response)
          retrieval_url = official_url
          capture_timestamp = nil
        else
          capture = latest_wayback_capture(official_url)
          raise "no Internet Archive capture for #{official_url}" unless capture

          retrieval_url = "https://web.archive.org/web/#{capture[:timestamp]}id_/#{capture[:original]}"
          File.binwrite(path, http_get(retrieval_url))
          capture_timestamp = capture[:timestamp]
        end
      end
      raise "#{kind}: downloaded file is not a PDF" unless File.binread(path, 5).start_with?("%PDF")

      {
        key: kind,
        path: path,
        official_url: official_url,
        retrieval_url: retrieval_url,
        capture_timestamp: capture_timestamp,
        retrieved_at: Time.now.utc.iso8601,
        sha256: Digest::SHA256.file(path).hexdigest,
        bytes: File.size(path),
      }
    end

    def fetch_pow(url, local_path: nil)
      path = File.join(@dest_dir, "pow.pdf")
      if local_path
        FileUtils.cp(local_path, path)
        retrieval_url = url
      else
        response = http_get(url)
        raise "POW download failed: #{url}" unless pdf?(response)

        File.binwrite(path, response)
        retrieval_url = url
      end
      raise "pow: downloaded file is not a PDF" unless File.binread(path, 5).start_with?("%PDF")

      {
        key: "x9-pow",
        path: path,
        official_url: url,
        retrieval_url: retrieval_url,
        capture_timestamp: nil,
        retrieved_at: Time.now.utc.iso8601,
        sha256: Digest::SHA256.file(path).hexdigest,
        bytes: File.size(path),
      }
    end

    private

    def pdf?(body)
      body.is_a?(String) && body.b.start_with?("%PDF")
    end

    def latest_wayback_capture(url)
      query = "http://web.archive.org/cdx/search/cdx?url=#{CGI.escape(url)}" \
              "&output=json&filter=statuscode:200&filter=mimetype:application/pdf"
      rows = JSON.parse(http_get(query))
      header = rows.shift
      index = %w[urlkey timestamp original mimetype statuscode digest length]
      rows = rows.map { |row| header.zip(row).to_h }
      row = rows.max_by { |r| r["timestamp"].to_s }
      return nil unless row

      { timestamp: row["timestamp"], original: row["original"], length: row["length"] }
    rescue JSON::ParserError, Net::OpenTimeout, Net::ReadTimeout => e
      warn "Wayback CDX query failed for #{url}: #{e.class}: #{e.message}"
      nil
    end

    def http_get(url, limit = 5)
      raise "too many redirects for #{url}" if limit.zero?

      uri = URI.parse(url)
      request = Net::HTTP::Get.new(uri)
      request["User-Agent"] = USER_AGENT
      response = Net::HTTP.start(uri.host, uri.port,
                                 use_ssl: uri.scheme == "https",
                                 open_timeout: 30, read_timeout: 120) do |http|
        http.request(request)
      end
      case response
      when Net::HTTPSuccess
        response.body
      when Net::HTTPRedirection
        http_get(URI.join(uri, response["location"]).to_s, limit - 1)
      else
        ""
      end
    end
  end
end
