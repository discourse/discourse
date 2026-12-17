# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class McpCategoryTool < McpTool
        private

        def category
          @category ||= DiscourseMcp::Tools::CategorySupport.find_category(parameters[:category_id])
          @category if guardian.can_see_category?(@category)
        end
      end
    end
  end
end
