# frozen_string_literal: true

module Boards
  class ColumnAssignment
    def initialize(topic:, guardian:, category_changed:)
      @topic = topic
      @guardian = guardian
      @category_changed = category_changed
    end

    def apply!(name)
      return if name.blank? || name == "*" || !enabled?
      return clear! if name == "nobody"

      assignee = User.find_by_username(name) || Group.find_by(name:)
      assignment = @topic.reload_assignment
      same_assignee = assignee && assignment&.assigned_to == assignee
      if same_assignee && assignment.active?
        ensure_eligible!(assignment) if @category_changed
        return
      end

      authorize!
      assigner = ::Assigner.new(@topic, @guardian.user)
      return reactivate!(assignment, assigner) if same_assignee

      assignment_error! unless assignee && assigner.assign(assignee)[:success]
    end

    def validate_reopening!
      return unless enabled? && SiteSetting.reassign_on_open

      Assignment
        .inactive
        .where(topic: @topic)
        .includes(:target, :assigned_to)
        .find_each { |assignment| ensure_eligible!(assignment) if assignment.target }
    end

    private

    def enabled?
      defined?(::Assigner) && SiteSetting.assign_enabled
    end

    def authorize!
      @guardian.ensure_can_edit!(@topic) unless @category_changed
      raise Discourse::InvalidAccess unless @guardian.can_assign?(@topic)
    end

    def ensure_eligible!(assignment)
      assigner = ::Assigner.new(assignment.target, @guardian.user)
      if !assignment.assigned_to || assigner.assignee_eligibility_failure(assignment.assigned_to)
        assignment_error!
      end
    end

    def reactivate!(assignment, assigner)
      reason =
        assigner.forbidden_reasons(
          assign_to: assignment.assigned_to,
          type: assignment.assigned_to_type,
          note: assignment.note,
          status: assignment.status,
          allow_self_reassign: false,
        )
      assignment_error! if reason
      assignment.reactivate!
    end

    def clear!
      assignments = Assignment.where(topic: @topic)
      return unless assignments.exists?

      authorize!
      # Inactive assignments would otherwise return when the topic or reply is restored.
      assignments.inactive.destroy_all
      assignments
        .active
        .includes(:target, :assigned_to)
        .find_each do |assignment|
          if assignment.target && assignment.assigned_to
            ::Assigner.new(assignment.target, @guardian.user).unassign
          else
            assignment.destroy!
          end
        end
    end

    def assignment_error!
      raise Discourse::InvalidParameters.new(I18n.t("boards.errors.column_assignment_not_applied"))
    end
  end
end
