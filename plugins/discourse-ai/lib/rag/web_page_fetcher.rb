# frozen_string_literal: true

module DiscourseAi
  module Rag
    class WebPageFetcher
      MAX_RESPONSE_BODY_LENGTH = 5.megabytes
      MAX_REDIRECTS = 5
      ACCEPT_HEADER = "text/markdown, */*"
      SUPPORTED_CONTENT_TYPES = %w[text/html application/xhtml+xml text/plain text/markdown].freeze

      FetchError = Class.new(StandardError)

      def self.fetch(url:, etag: nil, last_modified: nil)
        new(url:, etag:, last_modified:).fetch
      end

      def initialize(url:, etag:, last_modified:)
        @url = url
        @etag = etag
        @last_modified = last_modified
      end

      def fetch
        response = nil
        body = +""
        redirects = 0
        valid_target = true
        destination =
          FinalDestination.new(
            parse_uri(@url).to_s,
            headers: request_headers,
            max_redirects: MAX_REDIRECTS,
          )

        url =
          FinalDestination.with_url_policy(->(uri) { uri.userinfo.blank? }) do
            destination
              .get do |current, chunk|
                if !current.equal?(response)
                  response = current
                  body = +""
                  redirects += 1 if Net::HTTPRedirection === current
                end

                body << chunk if chunk
                if body.bytesize > MAX_RESPONSE_BODY_LENGTH
                  raise FetchError, "The page is larger than 5 MB"
                end
              end
              .tap { |result| valid_target = destination.validate_uri if !result }
          end

        if url && !(Net::HTTPSuccess === response)
          if destination.status_code == 200
            raise FetchError, "The page did not contain readable text"
          end
          raise FetchError, "The page returned HTTP #{destination.status_code}"
        end

        build_result(response, body, url, redirects, valid_target)
      rescue FetchError
        raise
      rescue *FinalDestination::REQUEST_ERRORS, URI::Error => error
        raise FetchError, error.message
      end

      private

      def request_headers
        {
          "Accept" => ACCEPT_HEADER,
          "User-Agent" => DiscourseAi::AiBot::USER_AGENT,
        }.tap do |headers|
          headers["If-None-Match"] = @etag if @etag.present?
          headers["If-Modified-Since"] = @last_modified if @last_modified.present?
        end
      end

      def parse_uri(url)
        uri = URI.parse(UrlHelper.normalized_encode(url))
        if !uri.scheme.in?(%w[http https]) || uri.host.blank? || uri.userinfo.present? ||
             !FinalDestination.new(uri.to_s).validate_uri
          raise FetchError, "The page URL is invalid"
        end

        uri
      end

      def build_result(response, body, url, redirects, valid_target)
        raise FetchError, "The page could not be fetched" if !response
        return { not_modified: true } if response.code == "304"

        if Net::HTTPRedirection === response && response["Location"].present?
          raise FetchError, "The page redirected too many times" if redirects > MAX_REDIRECTS
          raise FetchError, "The page URL is invalid" if !valid_target
          raise FetchError, "The page could not be fetched"
        end

        raise FetchError, "The page returned HTTP #{response.code}" if response.code != "200"
        raise FetchError, "The page could not be fetched" if !url

        content_type = response["Content-Type"].to_s.split(";", 2).first.to_s.downcase
        if content_type.present? && SUPPORTED_CONTENT_TYPES.exclude?(content_type)
          raise FetchError, "Unsupported content type: #{content_type}"
        end

        text =
          if content_type.in?(%w[text/plain text/markdown])
            body.force_encoding(Encoding::UTF_8).scrub
          else
            extract_html(body)
          end
        raise FetchError, "The page did not contain readable text" if text.blank?

        {
          not_modified: false,
          url:,
          text:,
          etag: response["ETag"],
          last_modified: response["Last-Modified"],
        }
      end

      def extract_html(html)
        document = Nokogiri.HTML5(html)
        document.search("script, style, noscript, template").remove

        main_content =
          document.at("article") || document.at("main") || document.at("[role='main']") ||
            document.at("#main") || document.at(".main") || document.at("#content") ||
            document.at(".content") || document.at("body")

        text_content(main_content)
      end

      def text_content(node)
        return "" if node.blank?

        segments =
          node
            .xpath(".//text()[not(ancestor::table)] | .//table[not(ancestor::table)]")
            .filter_map do |child|
              if child.name == "table"
                table_text = table_to_markdown(child) || normalize_whitespace(child.text)
                "\n\n#{table_text}\n\n" if table_text.present?
              else
                normalize_whitespace(child.text) if child.text.present?
              end
            end

        segments.join(" ").gsub(/ *\n */, "\n").gsub(/\n{3,}/, "\n\n").strip
      end

      def table_to_markdown(table)
        rows = table.xpath("./tr | ./thead/tr | ./tbody/tr | ./tfoot/tr")
        cells_by_row = rows.map { |row| row.xpath("./th | ./td") }
        column_count = cells_by_row.map(&:length).max.to_i
        return if column_count < 2

        cells_by_row.select! do |cells|
          cells.length == column_count && cells.all? { |cell| cell_span(cell) == [1, 1] }
        end
        return if cells_by_row.length < 2

        lines =
          cells_by_row.map do |cells|
            "| #{cells.map { |cell| table_cell_text(cell) }.join(" | ")} |"
          end
        lines.insert(1, "| #{Array.new(column_count, "---").join(" | ")} |")
        lines.join("\n")
      end

      def table_cell_text(cell)
        text = cell.xpath(".//text()[not(ancestor::table[ancestor::table])]").map(&:text)
        labels =
          cell
            .xpath(".//*[@aria-label] | self::*[@aria-label]")
            .filter_map { |element| element["aria-label"] if element.text.blank? }

        normalize_whitespace((text + labels.uniq).join(" ")).gsub("|", "\\|")
      end

      def cell_span(cell)
        [cell["rowspan"].presence&.to_i || 1, cell["colspan"].presence&.to_i || 1]
      end

      def normalize_whitespace(text)
        text.to_s.gsub(/\s+/, " ").strip
      end
    end
  end
end
