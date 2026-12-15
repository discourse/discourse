# frozen_string_literal: true

module Boards
  class TopicMutator
    def self.ensure_placement!(topic:, column:, guardian:)
      raise Discourse::NotFound unless guardian.can_discover_topic?(topic.reload)

      TopicSync.ensure_topic_retained_in_column!(topic:, column:)
    end

    def self.apply!(
      topic:,
      column:,
      guardian:,
      category_id: nil,
      tag_ids_to_add: [],
      enforce_assignment: false,
      skip_workflows: false
    )
      category_changed =
        apply_category_and_tags!(
          topic:,
          column:,
          guardian:,
          category_id:,
          tag_ids_to_add:,
          skip_workflows:,
        )
      apply_assignment!(topic:, column:, guardian:, category_changed:, enforce_assignment:)

      return unless status_changes?(topic, column)

      guardian.ensure_can_edit!(topic) unless category_changed
      move_topic_status(topic, column, guardian, guardian.user)
    end

    def self.apply_assignment!(topic:, column:, guardian:, category_changed:, enforce_assignment:)
      assignee = assignment_change(topic, column, category_changed:, enforce_assignment:)
      return unless assignee

      guardian.ensure_can_edit!(topic) unless category_changed
      move_topic_assignment(topic, assignee, guardian, guardian.user, enforce_assignment:)
    end

    def self.apply_category_and_tags!(
      topic:,
      column:,
      guardian:,
      category_id:,
      tag_ids_to_add:,
      skip_workflows: false
    )
      category_id ||= column.move_to_category_id
      if category_id.blank? || topic.category_id == category_id
        move_topic_tags(topic, column, guardian, tag_ids_to_add:)
        return false
      end

      guardian.ensure_can_edit!(topic)
      category = Category.find_by(id: category_id)
      raise Discourse::NotFound unless category
      guardian.ensure_can_move_topic_to_category!(category)
      tag_ids = ColumnTagResolver.resolve_topic_tag_ids(topic:, column:, category:, tag_ids_to_add:)
      parent_tag_ids = DiscourseTagging.missing_tag_parents(tag_ids, category:).values.flatten
      expected_tag_ids = tag_ids | parent_tag_ids
      changes = { category_id: }
      if expected_tag_ids.sort != topic.tag_ids.sort
        guardian.ensure_can_edit_tags!(topic)
        ensure_tag_limit!(tag_ids)
        changes[:tags] = Card.ordered_tags(tag_ids).map(&:name)
      end

      first_post = topic.first_post || topic.posts.with_deleted.order(:post_number).first
      raise Discourse::NotFound unless first_post

      Topic.transaction do
        revised =
          first_post.revise(
            guardian.user,
            changes,
            guardian:,
            bypass_bump: true,
            validate_post: false,
            bypass_rate_limiter: true,
            skip_revision: true,
            skip_tag_change_notifications: true,
            validate_tags_with_parents: true,
            skip_workflows:,
          )
        if !revised || topic.reload.category_id != category_id ||
             (expected_tag_ids - topic.tag_ids).present?
          raise Discourse::InvalidParameters.new(
                  I18n.t("boards.errors.topic_does_not_match_constraints"),
                )
        end
      end
      true
    end

    def self.move_topic_tags(topic, column, guardian, tag_ids_to_add: [])
      current_tag_ids = topic.tag_ids
      return if current_tag_ids.empty? && tag_ids_to_add.empty? && column.tag_id.blank?

      resolved_tag_ids = ColumnTagResolver.resolve_topic_tag_ids(topic:, column:, tag_ids_to_add:)
      return if resolved_tag_ids.sort == current_tag_ids.sort

      raise Discourse::InvalidAccess unless guardian.authenticated?
      guardian.ensure_can_edit_tags!(topic) if tag_ids_to_add.present? || !guardian.can_edit?(topic)
      ensure_tag_limit!(resolved_tag_ids)
      updated_tags = Card.ordered_tags(resolved_tag_ids).map(&:name)
      board_tag_ids = column.board.tag_ids
      tagged =
        DiscourseTagging.tag_topic_by_names(topic, guardian, updated_tags) do |tags|
          saved_tag_ids = tags.map(&:id)
          if (resolved_tag_ids - saved_tag_ids).present? ||
               (board_tag_ids.present? && !board_tag_ids.intersect?(saved_tag_ids))
            raise Discourse::InvalidParameters.new(I18n.t("boards.errors.column_tags_not_applied"))
          end
        end
      unless tagged
        raise Discourse::InvalidParameters.new(I18n.t("boards.errors.column_tags_not_applied"))
      end
    end

    def self.ensure_tag_limit!(tag_ids)
      limit = SiteSetting.max_tags_per_topic
      if tag_ids.size > limit
        raise Discourse::InvalidParameters.new(I18n.t("tags.too_many_tags_for_topic", count: limit))
      end
    end
    private_class_method :ensure_tag_limit!

    def self.assignment_change(topic, column, category_changed:, enforce_assignment:)
      name = column.move_to_assigned
      return if name.blank? || name == "*" || !defined?(::Assigner)

      if name == "nobody"
        return :unassign if Assignment.exists?(topic:)

        return
      end

      assignment = topic.reload_assignment
      assignee = column.configured_assignee
      if assignee.nil? && enforce_assignment
        raise Discourse::InvalidParameters.new(
                I18n.t("boards.errors.column_assignment_not_applied"),
              )
      end
      return if !category_changed && assignment&.active? && assignment.assigned_to == assignee

      assignee
    end
    private_class_method :assignment_change

    def self.status_changes?(topic, column)
      column.move_to_status.present? && topic.closed? != (column.move_to_status == "closed")
    end
    private_class_method :status_changes?

    def self.move_topic_assignment(topic, assignee, guardian, user, enforce_assignment:)
      validate_assignment_permission!(topic, guardian)

      assigner = ::Assigner.new(topic, user)

      if assignee == :unassign
        # Reopening the topic would restore assignments that were deactivated on close.
        Assignment.inactive.where(topic:).destroy_all
        assigner.unassign if topic.reload_assignment
        topic
          .posts
          .joins(:assignment)
          .where(assignments: { active: true })
          .find_each { |post| ::Assigner.new(post, user).unassign }
        return
      end

      assignment = topic.assignment
      accepted =
        if assignment&.assigned_to == assignee
          retain_topic_assignment(assignment, assigner, assignee)
        else
          result = assigner.assign(assignee)
          result[:success] || %i[already_assigned group_already_assigned].include?(result[:reason])
        end
      if enforce_assignment &&
           !(accepted && Assignment.active.exists?(target: topic, assigned_to: assignee))
        raise Discourse::InvalidParameters.new(
                I18n.t("boards.errors.column_assignment_not_applied"),
              )
      end
    end

    def self.retain_topic_assignment(assignment, assigner, assignee)
      if assignment.active?
        return assigner.can_assignee_see_target?(assignee) && assigner.can_be_assigned?(assignee)
      end

      forbidden_reason =
        assigner.forbidden_reasons(
          assign_to: assignee,
          type: assignment.assigned_to_type,
          note: nil,
          status: nil,
          allow_self_reassign: false,
        )
      return false if forbidden_reason

      assignment.reactivate!
      true
    end
    private_class_method :retain_topic_assignment

    def self.move_topic_status(topic, column, guardian, user)
      enabled = column.move_to_status == "closed"
      validate_status_permission!(topic, guardian, enabled)
      topic.update_status("closed", enabled, user)
    end

    def self.validate_assignment_permission!(topic, guardian)
      raise Discourse::InvalidAccess.new unless guardian.respond_to?(:can_assign?)
      raise Discourse::InvalidAccess.new unless guardian.can_assign?(topic)
    end

    def self.validate_status_permission!(topic, guardian, closing)
      allowed = closing ? guardian.can_close_topic?(topic) : guardian.can_open_topic?(topic)
      raise Discourse::InvalidAccess.new unless allowed
    end
  end
end
