# frozen_string_literal: true

require "nokogiri"
require_relative "text_normalization"

module DiscourseAi
  module DocumentExtractors
    class Html
      include TextNormalization

      MAX_INPUT_BYTES = 1 * 1024 * 1024
      DEFAULT_ALLOWED_SCHEMES = %w[http https mailto].freeze
      IGNORED_TAGS = %w[script style noscript template head svg iframe object embed].freeze
      BLOCK_TAGS = %w[
        p
        div
        section
        article
        main
        header
        footer
        nav
        aside
        figure
        figcaption
        dl
        dt
        dd
        hr
      ].freeze

      def self.convert(path, allowed_href_schemes: "", max_chars: DEFAULT_MAX_EXTRACTED_TEXT_CHARS)
        new(path, allowed_href_schemes:, max_chars:).convert
      end

      def initialize(path, allowed_href_schemes: "", max_chars: DEFAULT_MAX_EXTRACTED_TEXT_CHARS)
        @path = path
        @allowed_schemes =
          (
            DEFAULT_ALLOWED_SCHEMES +
              allowed_href_schemes.to_s.split("|").map { |s| s.strip.downcase }.reject(&:empty?)
          ).uniq
        @max_extracted_text_chars = max_chars
      end

      def convert
        html = read_input
        return "" if blank?(html)

        doc = Nokogiri.HTML5(html)
        body = doc.at("body") || doc
        return "" if body.nil?

        normalize_document_text(render_children(body).strip)
      end

      private

      attr_reader :path, :allowed_schemes

      def read_input
        input = File.binread(path, MAX_INPUT_BYTES + 1) || +""
        input = input.byteslice(0, MAX_INPUT_BYTES) if input.bytesize > MAX_INPUT_BYTES
        force_utf8(input.force_encoding(Encoding::UTF_8))
      end

      def render_children(node, list_depth: 0)
        node.children.map { |child| render_node(child, list_depth:) }.join
      end

      def render_node(node, list_depth: 0)
        return node.text.gsub(/[ \t\r\n]+/, " ") if node.text?
        return "" if !node.element?
        return "" if IGNORED_TAGS.include?(node.name) || node.key?("hidden")

        case node.name
        when "h1", "h2", "h3", "h4", "h5", "h6"
          level = node.name[1].to_i
          text = render_children(node, list_depth:).strip
          blank?(text) ? "" : "\n\n#{"#" * level} #{text}\n\n"
        when "br"
          "\n"
        when "i", "em"
          text = render_children(node, list_depth:).strip
          blank?(text) ? "" : "*#{text}*"
        when "b", "strong"
          text = render_children(node, list_depth:).strip
          blank?(text) ? "" : "**#{text}**"
        when "code"
          text = node.text
          blank?(text) ? "" : "`#{text}`"
        when "pre"
          text = node.text.strip
          blank?(text) ? "" : "\n\n```\n#{text}\n```\n\n"
        when "blockquote"
          text = render_children(node, list_depth:).strip
          return "" if blank?(text)
          quoted = text.lines.map { |line| "> #{line.rstrip}" }.join("\n")
          "\n\n#{quoted}\n\n"
        when "a"
          render_link(node, list_depth:)
        when "ul"
          render_list(node, ordered: false, list_depth:)
        when "ol"
          render_list(node, ordered: true, list_depth:)
        when "table"
          render_table(node)
        when *BLOCK_TAGS
          text = render_children(node, list_depth:).strip
          blank?(text) ? "" : "\n\n#{text}\n\n"
        else
          render_children(node, list_depth:)
        end
      end

      def render_link(node, list_depth:)
        text = render_children(node, list_depth:).strip
        href = node["href"].to_s.strip
        return text if blank?(href) || !allowed_href?(href)

        label = blank?(text) ? href : text
        "[#{label}](#{href})"
      end

      def allowed_href?(href)
        return true if href.start_with?("/", "#", "?") && !href.start_with?("//")

        scheme = href[/\A([a-z][a-z0-9+.-]*):/i, 1]
        return false if scheme.nil?

        allowed_schemes.include?(scheme.downcase)
      end

      def render_list(node, ordered:, list_depth:)
        indent = "  " * list_depth
        index = 0
        lines =
          node
            .element_children
            .select { |child| child.name == "li" }
            .filter_map do |item|
              index += 1
              prefix = ordered ? "#{index}. " : "- "
              text = render_children(item, list_depth: list_depth + 1).strip
              next if blank?(text)

              "#{indent}#{prefix}#{text}"
            end

        lines.empty? ? "" : "\n\n#{lines.join("\n")}\n\n"
      end

      def render_table(node)
        rows =
          node
            .xpath(".//tr")
            .filter_map do |row|
              cells =
                row.xpath("./th | ./td").map { |cell| normalize_inline_text(render_children(cell)) }
              cells.pop while !cells.empty? && blank?(cells.last)
              cells.empty? ? nil : cells.join("\t")
            end

        rows.empty? ? "" : "\n\n#{rows.join("\n")}\n\n"
      end
    end
  end
end
