# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListCategories < McpTool
        include ForumRead

        MCP_IDENTIFIER = "discourse_category_list"
        LEGACY_NAME = "categories"
        COLUMNS = {
          name: "Name",
          slug: "Slug",
          description: "Description",
          posts_year: "Posts Year",
          posts_month: "Posts Month",
          posts_week: "Posts Week",
          id: "id",
          parent_category_id: "parent_category_id",
        }.freeze

        def self.accepted_options
          [option(:read_private, type: :boolean, default: false)]
        end

        def self.signature
          {
            name: name,
            description:
              "Will list the categories on the current discourse instance, prefer to format with # in front of the category name",
          }
        end

        def invoke
          guardian = forum_guardian
          categories, visible_parent_ids =
            mcp_operation.visible_categories(guardian:, limit: 100, columns: COLUMNS.keys)
          rows =
            categories.map do |category|
              parent_id =
                (
                  if visible_parent_ids.include?(category.parent_category_id)
                    category.parent_category_id
                  end
                )
              [
                category.name,
                category.slug,
                category.description,
                category.posts_year,
                category.posts_month,
                category.posts_week,
                category.id,
                parent_id,
              ]
            end

          record_forum_reads(guardian, category_ids: rows.flat_map { |row| row.last(2) }.compact)
          @last_count = rows.length

          { rows: rows, column_names: COLUMNS.values }
        end

        private

        def description_args
          { count: @last_count || 0 }
        end
      end
    end
  end
end
