# frozen_string_literal: true

module Boards
  class ColumnTopicChanges
    def initialize(topic:, column:, guardian:, constraint_fix: nil)
      @topic = topic
      @guardian = guardian
      @board = column.board
      fix = constraint_fix.to_h.stringify_keys
      @category_id = repair_category_id(fix) || column.move_to_category_id || topic.category_id
      @category_changed = @category_id != topic.category_id
      @current_tag_ids = topic.tag_ids
      requested_ids =
        ColumnTagResolver.resolve_tag_ids(
          current_tag_ids: @current_tag_ids | repair_tag_ids(fix),
          column:,
        )

      # Moving can add a mandatory parent even when the submitted tags are unchanged.
      if requested_ids.sort != @current_tag_ids.sort ||
           (@category_changed && guardian.can_tag?(topic))
        tags = Tag.where(id: requested_ids).select(:id, :name, :target_tag_id)
        @tag_names = tags.map(&:name)
        @requested_tag_ids = tags.map { |tag| tag.target_tag_id || tag.id }
        @selection =
          DiscourseTagging::TagSelection.new(
            topic:,
            guardian:,
            category: destination_category,
            tags: @tag_names,
          )
      end
    end

    def matches_category?
      @board.category_ids.empty? || @board.category_ids.include?(@category_id)
    end

    def matches_tags?
      @board.tag_ids.empty? || @board.tag_ids.intersect?(projected_tag_ids)
    end

    def matches_board?
      matches_category? && matches_tags?
    end

    def apply!
      if @category_changed
        @guardian.ensure_can_edit!(@topic)
        @guardian.ensure_can_move_topic_to_category!(destination_category)
      end

      missing_tags = @selection && (@requested_tag_ids - projected_tag_ids).any?
      editing_tags = missing_tags || @selection&.changed?
      @guardian.ensure_can_edit_tags!(@topic) if editing_tags
      constraint_error! unless matches_board?
      return unless @category_changed || editing_tags

      if missing_tags || (@selection && !@selection.valid?)
        raise Discourse::InvalidParameters.new(I18n.t("boards.errors.column_tags_not_applied"))
      end

      @category_changed ? revise_category! : @selection.apply
    end

    private

    def repair_category_id(fix)
      value = fix["category_id"].presence
      return unless value

      id = Integer(value.to_s, 10, exception: false)
      constraint_error! if @board.category_ids.exclude?(id)
      id
    end

    def repair_tag_ids(fix)
      names = Array(fix["tag_names"]).uniq
      return [] if names.empty?

      ids = Tag.where(id: @board.tag_ids, name: names).ids
      constraint_error! if ids.size != names.size
      ids
    end

    def destination_category
      return @topic.category unless @category_changed

      @destination_category ||= Category.find_by(id: @category_id) || raise(Discourse::NotFound)
    end

    def projected_tag_ids
      @projected_tag_ids ||= @selection ? @selection.resolved_tags.map(&:id) : @current_tag_ids
    end

    def revise_category!
      first_post = @topic.first_post || @topic.posts.with_deleted.order(:post_number).first
      raise Discourse::NotFound unless first_post

      fields = { category_id: @category_id }
      fields[:tags] = @tag_names if @selection
      revised =
        first_post.revise(
          @guardian.user,
          fields,
          guardian: @guardian,
          bypass_bump: true,
          validate_post: false,
          bypass_rate_limiter: true,
          skip_revision: true,
          skip_tag_change_notifications: true,
        )
      unless revised && @topic.reload.category_id == @category_id &&
               @topic.tag_ids.sort == projected_tag_ids.sort
        constraint_error!
      end
    end

    def constraint_error!
      raise Discourse::InvalidParameters.new(
              I18n.t("boards.errors.topic_does_not_match_constraints"),
            )
    end
  end
end
