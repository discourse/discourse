# frozen_string_literal: true

module Boards
  class TopicMutator
    def self.apply!(
      topic:,
      column:,
      guardian:,
      changes: ColumnTopicChanges.new(topic:, column:, guardian:)
    )
      category_changed = changes.category_changed?
      apply_category_and_tags!(topic, guardian, changes)
      apply_assignment!(topic, column, guardian, category_changed:)

      return if column.move_to_status.blank?

      closing = column.move_to_status == "closed"
      return if topic.closed? == closing

      guardian.ensure_can_edit!(topic) unless category_changed
      allowed = closing ? guardian.can_close_topic?(topic) : guardian.can_open_topic?(topic)
      raise Discourse::InvalidAccess unless allowed

      validate_reopening_assignments!(topic, guardian) unless closing
      topic.update_status("closed", closing, guardian.user)
    end

    def self.apply_category_and_tags!(topic, guardian, changes)
      moving = changes.category_changed?
      editing_tags = changes.tag_edit_required?
      return unless moving || editing_tags

      changes.authorize!
      unless changes.valid_tags?
        raise Discourse::InvalidParameters.new(I18n.t("boards.errors.column_tags_not_applied"))
      end

      if moving
        first_post = topic.first_post || topic.posts.with_deleted.order(:post_number).first
        raise Discourse::NotFound unless first_post

        revised =
          first_post.revise(
            guardian.user,
            { category_id: changes.category_id, tags: changes.tag_names },
            guardian:,
            bypass_bump: true,
            validate_post: false,
            bypass_rate_limiter: true,
            skip_revision: true,
            skip_tag_change_notifications: true,
          )
        if !revised || topic.reload.category_id != changes.category_id ||
             topic.tag_ids.to_set != changes.projected_tag_ids.to_set
          raise Discourse::InvalidParameters.new(
                  I18n.t("boards.errors.topic_does_not_match_constraints"),
                )
        end
      elsif !changes.apply_tags!
        raise Discourse::InvalidParameters.new(I18n.t("boards.errors.column_tags_not_applied"))
      end
    end
    private_class_method :apply_category_and_tags!

    def self.apply_assignment!(topic, column, guardian, category_changed:)
      name = column.move_to_assigned
      return if name.blank? || name == "*" || !defined?(::Assigner) || !SiteSetting.assign_enabled

      if name == "nobody"
        return unless Assignment.exists?(topic:)
        ensure_assignment_permission!(topic, guardian, category_changed:)
        # An inactive assignment would otherwise return when the topic or reply is restored.
        Assignment.inactive.where(topic:).destroy_all
        Assignment
          .active
          .where(topic:)
          .includes(:target)
          .find_each do |assignment|
            target = assignment.target
            if target && assignment.assigned_to
              ::Assigner.new(target, guardian.user).unassign
            else
              assignment.destroy!
            end
          end
        return
      end

      assignee = User.find_by_username(name) || Group.find_by(name:)
      assignment = topic.reload_assignment
      assigner = ::Assigner.new(topic, guardian.user)
      valid = false

      if assignee && assignment&.assigned_to == assignee && assignment.active?
        return unless category_changed
        valid = !assigner.assignee_eligibility_failure(assignee)
      else
        ensure_assignment_permission!(topic, guardian, category_changed:)
        if assignee && assignment&.assigned_to == assignee
          reason =
            assigner.forbidden_reasons(
              assign_to: assignee,
              type: assignment.assigned_to_type,
              note: assignment.note,
              status: assignment.status,
              allow_self_reassign: false,
            )
          unless reason
            assignment.reactivate!
            valid = true
          end
        elsif assignee
          valid = assigner.assign(assignee)[:success]
        end
      end

      unless valid
        raise Discourse::InvalidParameters.new(
                I18n.t("boards.errors.column_assignment_not_applied"),
              )
      end
    end
    private_class_method :apply_assignment!

    def self.ensure_assignment_permission!(topic, guardian, category_changed:)
      guardian.ensure_can_edit!(topic) unless category_changed
      raise Discourse::InvalidAccess unless guardian.can_assign?(topic)
    end
    private_class_method :ensure_assignment_permission!

    def self.validate_reopening_assignments!(topic, guardian)
      unless defined?(::Assigner) && SiteSetting.assign_enabled && SiteSetting.reassign_on_open
        return
      end

      Assignment
        .inactive
        .where(topic:)
        .includes(:target, :assigned_to)
        .find_each do |assignment|
          next unless assignment.target

          if assignment.assigned_to.nil? ||
               ::Assigner.new(assignment.target, guardian.user).assignee_eligibility_failure(
                 assignment.assigned_to,
               )
            raise Discourse::InvalidParameters.new(
                    I18n.t("boards.errors.column_assignment_not_applied"),
                  )
          end
        end
    end
    private_class_method :validate_reopening_assignments!
  end
end
