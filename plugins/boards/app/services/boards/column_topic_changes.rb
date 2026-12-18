# frozen_string_literal: true

module Boards
  class ColumnTopicChanges
    attr_reader :category_id, :new_category, :tag_names, :tag_selection

    def initialize(topic:, column:, guardian:, constraint_fix: nil, apply_category: true)
      category_id, extra_tag_ids = column.board.resolve_constraint_fix(constraint_fix)
      @category_id =
        category_id || (column.move_to_category_id if apply_category) || topic.category_id
      if @category_id != topic.category_id
        @new_category = Category.find_by(id: @category_id)
        raise Discourse::NotFound unless new_category
      end

      @current_tag_ids = topic.tag_ids
      candidate_ids = @current_tag_ids | extra_tag_ids
      requested_ids = ColumnTagResolver.resolve_tag_ids(current_tag_ids: candidate_ids, column:)

      # TagSelection adds mandatory parents implicitly. Only choose between alternatives
      # when removing a sibling column tag would otherwise add every possible parent.
      if (candidate_ids - requested_ids).any?
        parents =
          DiscourseTagging.missing_tag_parents(
            requested_ids,
            category: new_category || topic.category,
          )
        requested_ids |=
          parents
            .values
            .select(&:many?)
            .flat_map { |ids| (ids & extra_tag_ids).presence || (ids & @current_tag_ids) }
      end

      tags_changed = requested_ids.sort != @current_tag_ids.sort
      # Moving can add a mandatory parent even when the submitted tags are unchanged.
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
