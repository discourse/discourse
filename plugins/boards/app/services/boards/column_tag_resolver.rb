# frozen_string_literal: true

module Boards
  module ColumnTagResolver
    def self.projected_topic_tag_ids(topic:, column:, category_id:, tag_ids_to_add: [])
      category =
        category_id == topic.category_id ? topic.category : Category.find_by(id: category_id)
      tag_ids =
        if column
          resolve_topic_tag_ids(topic:, column:, category:, tag_ids_to_add:)
        else
          topic.tag_ids | tag_ids_to_add
        end
      return tag_ids if tag_ids.empty?
      return tag_ids if category_id == topic.category_id && tag_ids.sort == topic.tag_ids.sort

      parent_tag_ids = DiscourseTagging.missing_tag_parents(tag_ids, category:).values.flatten
      return tag_ids if parent_tag_ids.empty?

      projected_tag_ids = tag_ids | parent_tag_ids
      projected_tags = Tag.where(id: projected_tag_ids).pluck(:name)
      if DiscourseTagging.filter_tags_violating_one_tag_from_group_per_topic(
           nil,
           category,
           projected_tags,
         ).empty?
        projected_tag_ids
      end
    end

    def self.resolve_topic_tag_ids(topic:, column:, category: topic.category, tag_ids_to_add: [])
      selected_tag_ids = normalize_tag_ids(tag_ids_to_add)
      current_tag_ids = topic.tag_ids
      requested_tag_ids = current_tag_ids | selected_tag_ids
      tag_ids = resolve_tag_ids(current_tag_ids: requested_tag_ids, column:)
      return tag_ids if column.tag_id.blank? && column.board.has_constraints? && topic.visible?
      return tag_ids if (requested_tag_ids - tag_ids).empty?

      parent_tag_ids =
        DiscourseTagging
          .missing_tag_parents(tag_ids, category:)
          .values
          .flat_map { |ids| (ids & selected_tag_ids).presence || (ids & current_tag_ids) }
      tag_ids | parent_tag_ids
    end

    def self.resolve_tag_ids(current_tag_ids:, column:)
      current_tag_ids = existing_tag_ids(normalize_tag_ids(current_tag_ids))
      board_column_tag_ids =
        existing_tag_ids(column.board.columns.filter_map { |c| c.tag_id.presence }.uniq)

      if column.tag_id.present?
        return current_tag_ids if board_column_tag_ids.exclude?(column.tag_id)

        sibling_tag_ids = board_column_tag_ids - [column.tag_id]
        (current_tag_ids - sibling_tag_ids + [column.tag_id]).uniq
      else
        current_tag_ids - board_column_tag_ids
      end
    end

    def self.normalize_tag_ids(values)
      Array(values).compact_blank.map { |value| Integer(value) }.reject(&:zero?).uniq
    rescue ArgumentError, TypeError
      raise Discourse::InvalidParameters.new(
              I18n.t("boards.errors.unknown_tag_ids", tag_ids: Array(values).join(",")),
            )
    end

    def self.existing_tag_ids(tag_ids)
      return [] if tag_ids.empty?

      Tag.where(id: tag_ids).pluck(:id)
    end
    private_class_method :existing_tag_ids
  end
end
