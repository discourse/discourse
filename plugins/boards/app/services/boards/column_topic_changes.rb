# frozen_string_literal: true

module Boards
  class ColumnTopicChanges
    attr_reader :category_id, :new_category, :tag_names, :tag_selection

    def initialize(topic:, column:, guardian:, constraint_fix: nil)
      category_id, extra_tag_ids = column.board.resolve_constraint_fix(constraint_fix)
      @category_id = category_id || column.move_to_category_id || topic.category_id
      if @category_id != topic.category_id
        @new_category = Category.find_by(id: @category_id)
        raise Discourse::NotFound unless new_category
      end

      @current_tag_ids = topic.tag_ids
      requested_ids =
        ColumnTagResolver.resolve_tag_ids(
          current_tag_ids: @current_tag_ids | extra_tag_ids,
          column:,
        )

      # Moving can add a mandatory parent even when the submitted tags are unchanged.
      tags_changed = requested_ids.sort != @current_tag_ids.sort
      check_parents = new_category && guardian.can_tag?(topic)
      return unless tags_changed || check_parents

      tags = Tag.where(id: requested_ids).select(:id, :name, :target_tag_id)
      @tag_names = tags.map(&:name)
      @requested_tag_ids = tags.map { |tag| tag.target_tag_id || tag.id }
      @tag_selection =
        DiscourseTagging::TagSelection.new(
          topic:,
          guardian:,
          category: new_category || topic.category,
          tags: tag_names,
        )
    end

    def tag_ids
      @tag_ids ||= tag_selection ? tag_selection.resolved_tags.map(&:id) : @current_tag_ids
    end

    def missing_tags?
      @requested_tag_ids.present? && (@requested_tag_ids - tag_ids).any?
    end
  end
end
