# frozen_string_literal: true

module Jobs
  module DiscourseWorkflows
    class ResumeWaitingExecution < ::Jobs::Base
      def execute(args)
        return unless SiteSetting.enable_discourse_workflows
        return if args[:resume_token].blank?

        execution =
          ::DiscourseWorkflows::Execution.find_by(
            id: args[:execution_id],
            status: :waiting,
            resume_token: args[:resume_token],
          )
        execution&.expire_wait!
      end
    end
  end
end
