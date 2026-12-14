# frozen_string_literal: true

module Boards
  module ColumnTagResolver
    def self.projected_topic_tag_ids(topic:, column:, category_id:, tag_ids_to_add: [])
      tag_ids = topic.tag_ids | tag_ids_to_add
      tag_ids = resolve_tag_ids(current_tag_ids: tag_ids, column:) if column
      return tag_ids if tag_ids.empty?
      return tag_ids if category_id == topic.category_id && tag_ids.sort == topic.tag_ids.sort

      category =
        category_id == topic.category_id ? topic.category : Category.find_by(id: category_id)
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

    def self.topic_matches_column_tags?(topic:, column:, resolved_tag_ids:)
      current_tag_ids = topic.tag_ids
      return true if resolved_tag_ids.sort == current_tag_ids.sort
      return false if column.tag_id.blank? || (resolved_tag_ids - current_tag_ids).present?

      parent_tag_ids =
        DiscourseTagging
          .missing_tag_parents(resolved_tag_ids, category: topic.category)
          .values
          .flatten
      (resolved_tag_ids | parent_tag_ids).sort == current_tag_ids.sort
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
