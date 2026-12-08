# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class McpCategoryTool < McpBackedTool
        LEGACY_NAME = nil

        def self.translation_key
          self::LEGACY_NAME
        end

        private

        def category
          @category ||= DiscourseMcp::Tools::CategorySupport.find_category(parameters[:category_id])
          @category if guardian.can_see_category?(@category)
        end

        alias_method :category_operation, :operation
      end
    end
  end
end
