# frozen_string_literal: true

require "email/sender"

module Jobs
  class SendAssignmentEmail < ::Jobs::Base
    def execute(args)
      assignment = Assignment.active.find_by(id: args[:assignment_id])
      return unless assignment

      assignee = assignment.assigned_to
      topic = assignment.topic
      return unless assignee.is_a?(User) && topic

      guardian = assignee.guardian
      return unless guardian.can_see?(topic) && guardian.can_see?(assignment.target)
      return if topic.muted?(assignee)

      message = AssignMailer.send_assignment(assignee.email, topic, assignment.assigned_by_user)
      Email::Sender.new(message, :assign_message).send
    end
  end
end
