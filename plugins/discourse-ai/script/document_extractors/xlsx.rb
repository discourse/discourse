# frozen_string_literal: true

require "nokogiri"
require_relative "text_normalization"
require_relative "zip_reader"

module DiscourseAi
  module DocumentExtractors
    class Xlsx
      include TextNormalization

      MAX_ENTRY_XML_BYTES = 10 * 1024 * 1024
      MAX_TOTAL_XML_BYTES = 30 * 1024 * 1024
      MAX_ZIP_ENTRIES = 1_000
      MAX_SHEETS = 50
      MAX_ROWS_PER_SHEET = 10_000
      MAX_COLUMNS = 200

      WORKBOOK_PATH = "xl/workbook.xml"
      WORKBOOK_RELS_PATH = "xl/_rels/workbook.xml.rels"
      SHARED_STRINGS_PATH = "xl/sharedStrings.xml"

      Sheet = Struct.new(:name, :path, keyword_init: true)

      class EntryTooLargeError < StandardError
      end

      def self.convert(path, max_chars: DEFAULT_MAX_EXTRACTED_TEXT_CHARS)
        new(path, max_chars:).convert
      end

      def initialize(path, max_chars: DEFAULT_MAX_EXTRACTED_TEXT_CHARS)
        @path = path
        @max_extracted_text_chars = max_chars
      end

      def convert
        ZipReader.open(
          path,
          max_entries: MAX_ZIP_ENTRIES,
          max_total_bytes: MAX_TOTAL_XML_BYTES,
        ) do |zip_file|
          shared_strings = shared_strings_for(zip_file)
          sheets = sheets_for(zip_file)

          sheet_texts = []
          extracted_chars = 0

          sheets
            .first(MAX_SHEETS)
            .each do |sheet|
              entry = zip_file.find_entry(sheet.path)
              next if blank?(entry) || entry.directory?

              xml = read_xml_entry(zip_file, entry)

              text = sheet_text(xml, shared_strings)
              next if blank?(text)

              sheet_text = "Sheet: #{sheet.name}\n\n#{text}"
              sheet_texts << sheet_text
              extracted_chars += sheet_text.length + 2
              break if extracted_chars > max_extracted_text_chars
            end

          normalize_document_text(sheet_texts.join("\n\n"))
        end
      end

      private

      attr_reader :path

      def shared_strings_for(zip_file)
        entry = zip_file.find_entry(SHARED_STRINGS_PATH)
        return [] if blank?(entry) || entry.directory?

        parse_shared_strings(read_xml_entry(zip_file, entry))
      end

      def parse_shared_strings(xml)
        doc = Nokogiri.XML(force_utf8(xml)) { |config| config.recover.nonet }
        doc.remove_namespaces!

        doc.xpath("//sst/si").map { |si| normalize_inline_text(string_item_text(si)) }
      end

      def sheets_for(zip_file)
        workbook_entry = zip_file.find_entry(WORKBOOK_PATH)
        return fallback_sheets(zip_file) if blank?(workbook_entry) || workbook_entry.directory?

        rels = {}
        rels_entry = zip_file.find_entry(WORKBOOK_RELS_PATH)
        if present?(rels_entry) && !rels_entry.directory?
          rels = workbook_relationships(read_xml_entry(zip_file, rels_entry))
        end

        workbook_xml = read_xml_entry(zip_file, workbook_entry)

        sheets = parse_workbook_sheets(workbook_xml, rels)
        sheets = fallback_sheets(zip_file) if sheets.empty?
        sheets
      end

      def workbook_relationships(xml)
        doc = Nokogiri.XML(force_utf8(xml)) { |config| config.recover.nonet }
        doc.remove_namespaces!

        doc
          .xpath("//Relationship")
          .each_with_object({}) do |relationship, memo|
            id = relationship["Id"]
            target = relationship["Target"]
            memo[id] = workbook_target_path(target) if present?(id) && present?(target)
          end
      end

      def parse_workbook_sheets(xml, rels)
        doc = Nokogiri.XML(force_utf8(xml)) { |config| config.recover.nonet }
        doc.remove_namespaces!

        doc
          .xpath("//sheets/sheet")
          .filter_map do |sheet|
            rel_id = sheet["id"]
            sheet_path = rels[rel_id]
            next if blank?(sheet_path)

            Sheet.new(
              name: presence(sheet["name"]) || File.basename(sheet_path, ".xml"),
              path: sheet_path,
            )
          end
      end

      def fallback_sheets(zip_file)
        zip_file
          .entries
          .select do |entry|
            entry.name.match?(%r{\Axl/worksheets/sheet\d+\.xml\z}) && !entry.directory?
          end
          .sort_by { |entry| entry.name.scan(/\d+/).last.to_i }
          .map
          .with_index { |entry, index| Sheet.new(name: "Sheet#{index + 1}", path: entry.name) }
      end

      def workbook_target_path(target)
        normalized_target = target.delete_prefix("/")
        normalized_target = File.join("xl", normalized_target) if !normalized_target.start_with?(
          "xl/",
        )
        Pathname.new(normalized_target).cleanpath.to_s
      end

      def read_xml_entry(zip_file, entry)
        zip_file.read_entry(entry, max_bytes: MAX_ENTRY_XML_BYTES)
      rescue ZipReader::EntryTooLargeError => e
        raise EntryTooLargeError, e.message
      end

      def sheet_text(xml, shared_strings)
        doc = Nokogiri.XML(force_utf8(xml)) { |config| config.recover.nonet }
        doc.remove_namespaces!

        rows = doc.xpath("//sheetData/row")
        return if blank?(rows)

        row_texts = []
        extracted_chars = 0

        rows
          .first(MAX_ROWS_PER_SHEET)
          .each do |row|
            text = row_text(row, shared_strings)
            next if blank?(text)

            row_texts << text
            extracted_chars += text.length + 1
            break if extracted_chars > max_extracted_text_chars
          end

        row_texts.join("\n")
      end

      def row_text(row, shared_strings)
        cells = row.xpath("./c")
        return if blank?(cells)

        values = []
        next_column_index = 0

        cells.each do |cell|
          column_index = column_index_for(cell["r"]) || next_column_index
          next_column_index = column_index + 1
          next if column_index >= MAX_COLUMNS

          values.concat([""] * (column_index - values.length)) if column_index > values.length
          values[column_index] = cell_text(cell, shared_strings)
        end

        values.pop while !values.empty? && blank?(values.last)
        values.join("\t")
      end

      def cell_text(cell, shared_strings)
        type = cell["t"]
        value = cell.at_xpath("./v")&.text

        text =
          case type
          when "s"
            shared_strings[value.to_i] if present?(value)
          when "inlineStr"
            string_item_text(cell.at_xpath("./is"))
          when "b"
            value.to_s == "1" ? "TRUE" : "FALSE" if present?(value)
          when "str", "e"
            value
          else
            presence(value) || formula_text(cell)
          end

        normalize_inline_text(text)
      end

      def formula_text(cell)
        formula = cell.at_xpath("./f")&.text
        present?(formula) ? "=#{formula}" : nil
      end

      def string_item_text(node)
        return if blank?(node)

        direct_text = node.xpath("./t").map(&:text).join
        return direct_text if present?(direct_text)

        node.xpath("./r/t").map(&:text).join
      end

      def column_index_for(reference)
        column_name = reference.to_s[/\A[A-Z]+/i]
        return if blank?(column_name)

        column_name.upcase.each_byte.reduce(0) { |index, char| (index * 26) + char - "A".ord + 1 } -
          1
      end
    end
  end
end
