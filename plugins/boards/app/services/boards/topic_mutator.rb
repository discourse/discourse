# frozen_string_literal: true

module Boards
  class TopicMutator
    def self.apply!(**args)
      new(**args).apply!
    end

    def initialize(
      topic:,
      column:,
      guardian:,
      skip_workflows: false,
      changes: ColumnTopicChanges.new(topic:, column:, guardian:)
    )
      @topic = topic
      @column = column
      @guardian = guardian
      @changes = changes
      @skip_workflows = skip_workflows
      @assigner = ::Assigner.new(topic, guardian.user) if defined?(::Assigner) &&
        SiteSetting.assign_enabled
    end

    def apply!
      apply_category_and_tags!
      apply_assignment! if @assigner
      apply_status!
    end

    def reconcile!
      changed = apply_category_and_tags!
      apply_assignment! if @assigner && @changes.new_category
      changed
    end

    private

    def apply_category_and_tags!
      if @changes.new_category
        @guardian.ensure_can_edit!(@topic)
        @guardian.ensure_can_move_topic_to_category!(@changes.new_category)
      end

      selection = @changes.tag_selection
      missing_tags = @changes.missing_tags?
      editing_tags = missing_tags || selection&.changed?
      @guardian.ensure_can_edit_tags!(@topic) if editing_tags
      constraint_error! unless @column.board.matches_constraints?(@changes)
      return false unless @changes.new_category || editing_tags

      if missing_tags || (selection && !selection.valid?)
        raise Discourse::InvalidParameters.new(I18n.t("boards.errors.column_tags_not_applied"))
      end

      @changes.new_category ? revise_category! : selection.apply
      true
    end

    def revise_category!
      first_post = @topic.first_post || @topic.posts.with_deleted.order(:post_number).first
      raise Discourse::NotFound unless first_post

      fields = { category_id: @changes.category_id }
      fields[:tags] = @changes.tag_names if @changes.tag_selection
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
          skip_workflows: @skip_workflows,
        )
      unless revised && @topic.reload.category_id == @changes.category_id &&
               @topic.tag_ids.sort == @changes.tag_ids.sort
        constraint_error!
      end
    end

    def apply_assignment!
      name = @column.move_to_assigned
      return if name.blank? || name == "*"

      if name == "nobody"
        return unless @assigner.any_assignments?
        @guardian.ensure_can_edit!(@topic) unless @changes.new_category
        return @assigner.unassign_all
      end

      assignee = @column.configured_assignee
      return if !@changes.new_category && @assigner.assigned_to?(assignee)

      @guardian.ensure_can_edit!(@topic) unless @changes.new_category
      result = @assigner.assign_or_reactivate(assignee)
      raise Discourse::InvalidAccess if result[:reason] == :forbidden_assigner_not_allowed
      assignment_error! unless result[:success]
    end

    def apply_status!
      return if @column.move_to_status.blank?

      closing = @column.move_to_status == "closed"
      return if @topic.closed? == closing

      @guardian.ensure_can_edit!(@topic) unless @changes.new_category
      allowed = closing ? @guardian.can_close_topic?(@topic) : @guardian.can_open_topic?(@topic)
      raise Discourse::InvalidAccess unless allowed

      assignment_error! if !closing && @assigner && !@assigner.can_reassign_on_open?
      @topic.update_status("closed", closing, @guardian.user)
    end

    def assignment_error!
      raise Discourse::InvalidParameters.new(I18n.t("boards.errors.column_assignment_not_applied"))
    end

    def constraint_error!
      raise Discourse::InvalidParameters.new(
              I18n.t("boards.errors.topic_does_not_match_constraints"),
            )
    end
  end
end
