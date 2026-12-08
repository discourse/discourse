# frozen_string_literal: true

module Boards
  class Action::SelectColumnConstraintFix < Service::ActionBase
    option :topic
    option :column
    option :categories_needed
    option :tags_needed
    option :guardian

    def call
      category = column.move_to_category || topic.category
      fix = {}

      if categories_needed.present?
        categories = Category.where(id: categories_needed).index_by(&:id)
        category =
          categories_needed
            .filter_map { |id| categories[id] }
            .find { |candidate| guardian.can_move_topic_to_category?(candidate) }
        return unless category

        fix["category_id"] = category.id
      end

      if tags_needed.present?
        sibling_tag_names =
          Tag.where(id: column.board.columns.where.not(id: column.id).select(:tag_id)).pluck(:name)
        candidates = tags_needed - sibling_tag_names
        if candidates.present?
          column_tag_ids =
            ColumnTagResolver.resolve_tag_ids(current_tag_ids: topic.tag_ids, column:)
          tag =
            DiscourseTagging.filter_allowed_tags(
              guardian,
              for_topic: true,
              category:,
              only_tag_names: candidates,
              selected_tag_ids: topic.tag_ids | column_tag_ids,
              exclude_synonyms: true,
            ).min_by(&:name)
          fix["tag_names"] = [tag.name] if tag
        end
      end

      fix
    end
  end
end
