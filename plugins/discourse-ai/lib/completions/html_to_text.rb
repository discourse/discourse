# frozen_string_literal: true

require "html_to_markdown"

module DiscourseAi
  module Completions
    class HtmlToText
      include TextNormalization

      MAX_INPUT_BYTES = 1 * 1024 * 1024

      def self.convert(path, allowed_href_schemes: nil)
        new(path, allowed_href_schemes:).convert
      end

      def initialize(path, allowed_href_schemes: nil)
        @path = path
        @allowed_href_schemes = allowed_href_schemes
      end

      def convert
        opts = @allowed_href_schemes.nil? ? {} : { allowed_href_schemes: @allowed_href_schemes }
        normalize_document_text(::HtmlToMarkdown.new(read_input, opts).to_markdown)
      end

      private

      attr_reader :path

      def read_input
        input = File.binread(path, MAX_INPUT_BYTES + 1) || +""
        input = input.byteslice(0, MAX_INPUT_BYTES) if input.bytesize > MAX_INPUT_BYTES

        Encodings.force_utf8(input.force_encoding(Encoding::UTF_8))
      end
    end
  end
end
