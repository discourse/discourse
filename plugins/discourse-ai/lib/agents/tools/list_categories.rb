# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListCategories < Tool
        include ForumRead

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

        def self.name
          "categories"
        end

        def invoke
          columns = {
            name: "Name",
            slug: "Slug",
            description: "Description",
            posts_year: "Posts Year",
            posts_month: "Posts Month",
            posts_week: "Posts Week",
            id: "id",
            parent_category_id: "parent_category_id",
          }

          guardian = forum_guardian
          categories = Category.secured(guardian)
          rows = categories.limit(100).pluck(*columns.keys)
          parent_ids = rows.filter_map(&:last).uniq
          if parent_ids.present?
            visible_parents = categories.where(id: parent_ids).pluck(:id).to_set
            rows.each { |row| row[-1] = nil if visible_parents.exclude?(row.last) }
          end

          if guardian.authenticated? && read_snapshot
            read_snapshot.record_forum_reads(
              category_ids: rows.flat_map { |row| row.last(2) }.compact,
            )
          end
          @last_count = rows.length

          { rows: rows, column_names: columns.values }
        end

        private

        def description_args
          { count: @last_count || 0 }
        end
      end
    end
  end
end
