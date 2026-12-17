# frozen_string_literal: true

<<<<<<< refs/backport/target
require "nokogiri"
require "pathname"
require "compression/safe_zip_reader"

module DiscourseAi
  module Completions
    class XlsxToText
      MAX_ENTRY_XML_BYTES = 10 * 1024 * 1024
      MAX_TOTAL_XML_BYTES = 30 * 1024 * 1024
      MAX_ZIP_ENTRIES = 1_000
      MAX_EXTRACTED_TEXT_CHARS = 100_001
      MAX_SHEETS = 50
      MAX_ROWS_PER_SHEET = 10_000
      MAX_COLUMNS = 200

      WORKBOOK_PATH = "xl/workbook.xml"
      WORKBOOK_RELS_PATH = "xl/_rels/workbook.xml.rels"
      SHARED_STRINGS_PATH = "xl/sharedStrings.xml"

      Sheet = Struct.new(:name, :path, keyword_init: true)

      class EntryTooLargeError < StandardError
      end

=======
module DiscourseAi
  module Completions
    class XlsxToText
>>>>>>> refs/backport/source
      def self.convert(path)
        SandboxedDocumentExtractor.extract_text("xlsx", path)
      end

      def normalize_inline_text(text)
        force_utf8(text).gsub("\u00A0", " ").gsub(/[ \t\r\n]+/, " ").strip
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
