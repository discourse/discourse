# frozen_string_literal: true

module Boards
  class Action::SelectColumnConstraintFix < Service::ActionBase
    option :topic
    option :column
    option :categories_needed
    option :tags_needed
    option :guardian

    def call
      return {} if categories_needed.blank? && tags_needed.blank?

      categories =
        if categories_needed.present?
          by_id = Category.where(id: categories_needed).index_by(&:id)
          categories_needed
            .filter_map { |id| by_id[id] }
            .select do |category|
              next false unless guardian.can_see_category?(category)
              next true if category.id == topic.category_id
              next false if category.uncategorized? && !SiteSetting.allow_uncategorized_topics

              guardian.can_move_topic_to_category?(category)
            end
        else
          [column.move_to_category || topic.category]
        end
      return if categories.empty?

      current_tag_ids = topic.tag_ids
      column_tag_ids = ColumnTagResolver.resolve_tag_ids(current_tag_ids:, column:)
      column_tag_names = Tag.where(id: column_tag_ids).pluck(:name)
      existing_tag_names = topic.tags.pluck(:name)
      board_tag_ids = column.board.tag_ids
      sibling_tags =
        Tag
          .where(id: column.board.columns.where.not(id: column.id).select(:tag_id))
          .pluck(:id, :name)
          .to_h
      candidates = Array(tags_needed) - sibling_tags.values

      categories.each do |category|
        allowed_tags =
          if candidates.present?
            DiscourseTagging.filter_allowed_tags(
              guardian,
              for_topic: true,
              category:,
              only_tag_names: candidates,
              selected_tag_ids: column_tag_ids,
              exclude_synonyms: true,
            ).sort_by(&:name)
          else
            []
          end
        allowed_tags.unshift(nil) if categories_needed.present?
        allowed_tags.each do |candidate|
          submitted_tag_names = column_tag_names | Array(candidate&.name)
          new_tag_names = submitted_tag_names - existing_tag_names
          if new_tag_names.present?
            saved_tags =
              DiscourseTagging.existing_tags_for_saving(
                submitted_tag_names,
                category:,
                existing_tag_names:,
              )
            next if (new_tag_names - saved_tags.map(&:name)).present?
          end

          final_tag_ids = column_tag_ids | Array(candidate&.id)
          parent_tag_ids =
            if category&.id != topic.category_id || final_tag_ids.sort != current_tag_ids.sort
              DiscourseTagging.missing_tag_parents(final_tag_ids, category:).values.flatten
            else
              []
            end
          next if column.tag_id.blank? && sibling_tags.keys.intersect?(parent_tag_ids)
          if board_tag_ids.present? || (candidate.nil? && tags_needed.present?)
            next unless board_tag_ids.intersect?(final_tag_ids | parent_tag_ids)
          end

          final_tag_names = submitted_tag_names
          if parent_tag_ids.present?
            final_tag_names = submitted_tag_names | Tag.where(id: parent_tag_ids).pluck(:name)
            conflicts =
              DiscourseTagging.filter_tags_violating_one_tag_from_group_per_topic(
                nil,
                category,
                final_tag_names,
              )
            next if conflicts.present?
          end

          unless DiscourseTagging.validate_category_tags(
                   guardian,
                   topic.dup,
                   category,
                   submitted_tag_names,
                   requirement_tags: final_tag_names,
                   category_restriction_tags: (new_tag_names if category&.id == topic.category_id),
                 )
            next
          end

          fix = {}
          fix["tag_ids"] = [candidate.id] if candidate
          fix["category_id"] = category.id if categories_needed.present?
          return fix
        end
      end

      {}
    end
  end
end
