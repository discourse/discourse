# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class WebhookWriteTool < McpWriteTool
        MCP_CONFIRMATION_FIELDS = %w[
          confirm_external_delivery
          confirm_activate
          confirm_wildcard
          confirm_insecure_http
          confirm_disable_tls_verification
          confirm_update
          confirm_scope_replacement
          confirm_clear_secret
          confirm_delete
          confirm_external_request
          confirm_redelivery
          expected_destination_fingerprint
          expected_active
          expected_event_status
        ].freeze

        def self.authorized_guardian?(guardian)
          guardian.is_admin?
        end

        # Webhook payloads and secrets are admin-only data.
        def self.reviewable_by_moderator?
          false
        end

        def self.redacted_approval_parameters
          %w[secret]
        end

        def approval_parameters
          entries =
            super.map do |param|
              if param[:label] == "secret" && param[:value].blank?
                { label: "secret", value: "cleared" }
              else
                param
              end
            end
          [webhook_destination_label, *entries].compact
        end

        private

        def webhook_destination_label
          return if parameters[:webhook_id].blank?
          return if !self.class.authorized_guardian?(actor_guardian)

          hook = WebHook.find_by(id: parameters[:webhook_id])
          return if !hook

          origin = DiscourseMcp::Tools::WebHookSupport.destination_origin(hook)
          { label: "destination", value: origin } if origin
        end

        def not_allowed_message
          I18n.t("discourse_ai.ai_bot.webhooks.errors.write_not_allowed")
        end
      end
    end
  end
end
