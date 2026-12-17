# frozen_string_literal: true

module Boards
  class ColumnTopicChanges
    attr_reader :category_id, :tag_names

    def initialize(topic:, column:, guardian:, category_id: nil, tag_ids_to_add: [])
      @current_category_id = topic.category_id
      @topic = topic
      @guardian = guardian
      @board = column.board
      @category_id = category_id || column.move_to_category_id || topic.category_id
      if category_changed?
        category = Category.find_by(id: @category_id)
        raise Discourse::NotFound unless category
      end

      @current_tag_ids = topic.tag_ids
      requested_ids =
        ColumnTagResolver.resolve_tag_ids(
          current_tag_ids: @current_tag_ids | tag_ids_to_add,
          column:,
        )
      @tag_names = []
      if requested_ids.to_set == @current_tag_ids.to_set &&
           !(category_changed? && guardian.can_tag?(topic))
        return
      end

      @requested_tags = Tag.where(id: requested_ids).to_a
      @tag_names = @requested_tags.map(&:name)
      @selection =
        DiscourseTagging::TagSelection.new(
          topic:,
          guardian:,
          category: category || topic.category,
          tags: @tag_names,
        )
    end

    def category_changed?
      category_id != @current_category_id
    end

    def tag_edit_required?
      projected_tag_ids.to_set != @current_tag_ids.to_set || missing_requested_tags?
    end

    def authorize!
      if category_changed?
        @guardian.ensure_can_edit!(@topic)
        @guardian.ensure_can_move_topic_to_category!(category_id)
      end
      @guardian.ensure_can_edit_tags!(@topic) if tag_edit_required?
    end

    def valid_tags?
      !@selection || (!missing_requested_tags? && @selection.valid?)
    end

    def apply_tags!
      @selection.apply
    end

    def matches_category?
      @board.category_ids.empty? || @board.category_ids.include?(category_id)
    end

    def matches_tags?
      @board.tag_ids.empty? || @board.tag_ids.intersect?(projected_tag_ids)
    end

    def matches_board?
      matches_category? && matches_tags?
    end

    def ensure_matches_board!
      unless matches_board?
        authorize!
        raise Discourse::InvalidParameters.new(
                I18n.t("boards.errors.topic_does_not_match_constraints"),
              )
      end
    end

    def projected_tag_ids
      @projected_tag_ids ||= @selection ? @selection.resolved_tags.map(&:id) : @current_tag_ids
    end

    private

    def missing_requested_tags?
      return false unless @selection

      @requested_tags.any? { |tag| projected_tag_ids.exclude?(tag.target_tag_id || tag.id) }
    end
  end
end
