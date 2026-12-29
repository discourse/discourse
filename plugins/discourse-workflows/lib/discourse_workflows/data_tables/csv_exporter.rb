# frozen_string_literal: true

require "csv"

module DiscourseWorkflows
  module DataTables
    class CsvExporter
      FORMULA_PREFIX_REGEX = /\A(?:[\t\r]|[[:space:]]*[=+\-@])/

      def initialize(facade, query:)
        @db = RailsMultisite::ConnectionManagement.current_db
        @facade = facade
        @data_table = facade.data_table
        @query = query
      end

      def filename
        base_name = @data_table.name.to_s.parameterize
        base_name = "data-table-#{@data_table.id}" if base_name.blank?
        "#{base_name}.csv"
      end

      def each
        yield Encodings::BOM + CSV.generate_line(@query.column_names)

        # Rack may consume the body after the request's site connection is released.
        RailsMultisite::ConnectionManagement.with_connection(@db) do
          @facade.each_batch(@query) do |rows|
            chunk =
              CSV.generate do |csv|
                rows.each do |row|
                  csv << @query.column_names.map { |name| sanitize_cell(row[name]) }
                end
              end
            yield chunk
          end
        end
      end

      private

      def sanitize_cell(value)
        return value unless value.is_a?(String) && FORMULA_PREFIX_REGEX.match?(value)
        "'#{value}"
      end
    end
  end
end
