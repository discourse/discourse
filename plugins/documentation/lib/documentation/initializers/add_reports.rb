# frozen_string_literal: true

module ::Documentation
  module Initializers
    class AddReports < Initializer
      def apply
        plugin.add_report("doc_categories_missing_topics") do |report|
          Documentation::Reports::MissingTopicsReport.new(report).run
        end

        plugin.add_report("doc_categories_extraneous_items") do |report|
          Documentation::Reports::ExtraneousItemsReport.new(report).run
        end
      end
    end
  end
end
