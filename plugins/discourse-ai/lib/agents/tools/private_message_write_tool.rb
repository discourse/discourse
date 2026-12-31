# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class PrivateMessageWriteTool < McpTool
        prepend PrivateConversationOnly

        def self.available_for_context?(context)
          super && context&.user.is_a?(User) && context.user.human? && !context.user.suspended?
        end

        def invoke
          if !context&.user.is_a?(User) || !context.user.human? || context.user.suspended?
            return error_response(I18n.t("discourse_ai.ai_bot.personal_writes.errors.not_allowed"))
          end

          perform(mcp_arguments)
        rescue Discourse::InvalidAccess, Discourse::SiteArchived
          error_response(I18n.t("discourse_ai.ai_bot.personal_writes.errors.not_allowed"))
        rescue RateLimiter::LimitExceeded => e
          error_response(e.description)
        rescue ActiveRecord::RecordInvalid,
               ActiveRecord::RecordNotSaved,
               Topic::UserExists,
               Topic::NotAllowed,
               Discourse::InvalidParameters,
               DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        private

        def perform(_arguments)
          raise NotImplementedError
        end

        def bypass_ai_reply_custom_fields
          { DiscourseAi::AiBot::Playground::BYPASS_AI_REPLY_CUSTOM_FIELD => true }
        end

        def targets_active_conversation?(arguments)
          context.topic_id.present? && arguments.fetch("topic_id").to_i == context.topic_id.to_i
        end
      end
    end
  end
end
