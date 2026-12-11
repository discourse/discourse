# frozen_string_literal: true

module Boards
  class Action::SelectColumnConstraintFix < Service::ActionBase
    option :topic
    option :column
    option :categories_needed
    option :tags_needed
    option :guardian

    def call
      categories =
        if categories_needed.present?
          by_id = Category.where(id: categories_needed).index_by(&:id)
          categories_needed
            .filter_map { |id| by_id[id] }
            .select { |category| guardian.can_move_topic_to_category?(category) }
        else
          [column.move_to_category || topic.category]
        end
      return if categories.empty?
      if tags_needed.blank?
        return categories_needed.present? ? { "category_id" => categories.first.id } : {}
      end

      sibling_tags = Tag.where(id: column.board.columns.where.not(id: column.id).select(:tag_id))
      candidates = tags_needed - sibling_tags.pluck(:name)
      return {} if candidates.empty?

      column_tag_ids = ColumnTagResolver.resolve_tag_ids(current_tag_ids: topic.tag_ids, column:)
      categories.each do |category|
        required_tag_groups =
          if category && !guardian.is_admin?
            category
              .category_required_tag_groups
              .includes(tag_group: :tags)
              .map { |requirement| [requirement.tag_group.tags.map(&:id), requirement.min_count] }
          else
            []
          end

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
              required_tag_groups.all? do |group_tag_ids, min_count|
                (final_tag_ids & group_tag_ids).size >= min_count
              end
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
