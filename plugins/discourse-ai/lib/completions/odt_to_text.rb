# frozen_string_literal: true

module DiscourseAi
  module Completions
    class OdtToText
<<<<<<< refs/backport/target
      MAX_ENTRY_XML_BYTES = 10 * 1024 * 1024
      MAX_TOTAL_XML_BYTES = 30 * 1024 * 1024
      MAX_ZIP_ENTRIES = 1_000
      MAX_EXTRACTED_TEXT_CHARS = 100_001
      MAX_PARAGRAPHS = 20_000
      MAX_LIST_DEPTH = 20

      CONTENT_PATH = "content.xml"

      class EntryTooLargeError < StandardError
      end

=======
>>>>>>> refs/backport/source
      def self.convert(path)
        SandboxedDocumentExtractor.extract_text("odt", path)
      end

      def normalize_document_text(text)
        force_utf8(text)
          .gsub("\u00A0", " ")
          .gsub(/\r\n?/, "\n")
          .gsub(/[ \t]+\n/, "\n")
          .gsub(/\n{3,}/, "\n\n")
          .strip
      end

      def force_utf8(text)
        text.to_s.encode("UTF-8", invalid: :replace, undef: :replace, replace: "")
      end
    end
  end
end
