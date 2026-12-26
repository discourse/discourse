# frozen_string_literal: true

module DiscourseWorkflows
  module AdminAssistant
    class Capability
      FEATURE = :workflow_authoring
      SETTINGS = %i[
        discourse_ai_enabled
        enable_discourse_workflows
        discourse_workflows_ai_authoring_enabled
      ].freeze

      def self.status(user:, phase:)
        access(user:, phase:).allowed ? public_status : :restricted
      end

      def self.authorized?(user)
        user&.admin? && user.guardian.can_manage_workflows?
      end

      def self.visible?(user)
        authorized?(user) && status(user:, phase: :visibility) == :available
      end

      def self.public_status
        return :disabled unless SiteSetting.discourse_ai_enabled && AiAuthoringEnqueuer.enabled?

        agent = authoring_agent
        return :unconfigured if !agent&.enabled?

        model_id = agent.default_llm_id || SiteSetting.ai_default_llm_model.presence
        model = LlmModel.find_by(id: model_id)
        return :unconfigured if !model&.valid?

        :available
      end
      private_class_method :public_status

      def self.message(user:, phase:)
        access = access(user:, phase:)
        return access.message if !access.allowed && access.message.present?

        key = access.allowed ? public_status : :restricted
        I18n.t("discourse_workflows.admin_assistant.availability.#{key}")
      end

      # Checks `admin?` rather than `authorized?`: `can_manage_workflows?` is nil while
      # the plugin is disabled, which is one of the reasons to explain. Checks access once
      # so site policies see a single request per prompt.
      def self.unavailable_explanation(user)
        return if !user&.admin?

        access = access(user:, phase: :visibility)
        status = access.allowed ? public_status : :restricted
        return if status == :available

        reason =
          (access.message if !access.allowed).presence ||
            I18n.t("discourse_workflows.admin_assistant.availability.#{status}")
        if status == :disabled
          reason = [
            reason,
            DiscourseAi::Agents::AdminAssistantAccess.settings_off_text(SETTINGS),
          ].compact_blank.join(" ")
        end

        I18n.t("discourse_workflows.admin_assistant.unavailable_prompt", reason:)
      end

      def self.access(user:, phase:)
        DiscourseAi::Agents::AdminAssistantAccess.check(feature: FEATURE, user:, phase:)
      end
      private_class_method :access

      def self.authoring_agent
        configured_id = SiteSetting.discourse_workflows_workflow_authoring_agent.to_i
        default_id =
          DiscourseAi::Agents::Agent.external_agent_id(DiscourseWorkflows::AiWorkflowAuthor)
        AiAgent.find_by(id: configured_id) || AiAgent.find_by(id: default_id)
      end
      private_class_method :authoring_agent
    end
  end
end
