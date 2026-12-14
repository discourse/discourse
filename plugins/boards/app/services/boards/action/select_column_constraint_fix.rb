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
              guardian.can_see_category?(category) && guardian.can_move_topic_to_category?(category)
            end
        else
          [column.move_to_category || topic.category]
        end
      return if categories.empty?

      column_tag_ids = ColumnTagResolver.resolve_tag_ids(current_tag_ids: topic.tag_ids, column:)
      column_tag_names = Tag.where(id: column_tag_ids).pluck(:name)
      if tags_needed.blank?
        selected_category =
          categories.find do |candidate|
            DiscourseTagging.validate_category_tags(
              guardian,
              topic.dup,
              candidate,
              column_tag_names,
            )
          end
        return selected_category ? { "category_id" => selected_category.id } : {}
      end

      sibling_tags =
        Tag
          .where(id: column.board.columns.where.not(id: column.id).select(:tag_id))
          .pluck(:id, :name)
          .to_h
      candidates = tags_needed - sibling_tags.values
      return {} if candidates.empty?

      categories.each do |category|
        tag =
          DiscourseTagging
            .filter_allowed_tags(
              guardian,
              for_topic: true,
              category:,
              only_tag_names: candidates,
              selected_tag_ids: column_tag_ids,
              exclude_synonyms: true,
            )
            .sort_by(&:name)
            .find do |candidate|
              final_tag_ids = column_tag_ids | [candidate.id]
              parent_tag_ids =
                DiscourseTagging.missing_tag_parents(final_tag_ids, category:).values.flatten
              next false if sibling_tags.keys.intersect?(parent_tag_ids)

              tag_names = column_tag_names | [candidate.name]
              final_tag_names = tag_names
              if parent_tag_ids.present?
                final_tag_names = tag_names | Tag.where(id: parent_tag_ids).pluck(:name)
                conflicts =
                  DiscourseTagging.filter_tags_violating_one_tag_from_group_per_topic(
                    nil,
                    category,
                    final_tag_names,
                  )
                next false if conflicts.present?
              end

              # A category revision validates the submitted tags before tagging adds parents.
              validation_tag_names = category&.id == topic.category_id ? final_tag_names : tag_names
              DiscourseTagging.validate_category_tags(
                guardian,
                topic.dup,
                category,
                validation_tag_names,
              )
            end
        next unless tag

        fix = { "tag_ids" => [tag.id] }
        fix["category_id"] = category.id if categories_needed.present?
        return fix
      end

      {}
    end
  end
end
