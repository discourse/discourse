# frozen_string_literal: true

module DiscourseAi
  module DocumentExtractors
    module TextNormalization
      BOM = "\u{FEFF}"
      DEFAULT_MAX_EXTRACTED_TEXT_CHARS = 100_001

      def blank?(value)
        case value
        when nil, false
          true
        when String
          value.strip.empty?
        else
          value.respond_to?(:empty?) ? value.empty? : false
        end
      end

      def present?(value)
        !blank?(value)
      end

      def presence(value)
        value if present?(value)
      end

      def force_utf8(text)
        encoded = text.to_s.encode(Encoding::UTF_8, undef: :replace, invalid: :replace, replace: "")
        encoded.delete_prefix!(BOM) if !encoded.empty?
        encoded
      end

      def max_extracted_text_chars
        @max_extracted_text_chars || DEFAULT_MAX_EXTRACTED_TEXT_CHARS
      end

      def normalize_document_text(text)
        force_utf8(text)[0, max_extracted_text_chars]
          .gsub("\u00A0", " ")
          .gsub(/\r\n?/, "\n")
          .gsub(/[ \t]+\n/, "\n")
          .gsub(/\n{3,}/, "\n\n")
          .strip
      end

      def normalize_inline_text(text)
        force_utf8(text).gsub("\u00A0", " ").gsub(/\s+/, " ").strip
      end
    end
  end
end
