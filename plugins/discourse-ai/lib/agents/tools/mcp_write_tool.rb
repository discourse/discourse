# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      # An agent write tool that shares an MCP write operation, runs only from
      # private conversations, and requires approval through ReviewableAiToolAction.
      class McpWriteTool < McpTool
        def self.requires_approval?
          true
        end

        def self.mandatory_approval?
          true
        end

        def self.available_for_context?(context)
          super && mcp_tool.available? && context&.user.present? &&
            authorized_guardian?(context.user.guardian) && !!context.private_conversation_for_tools?
        end

        def self.authorized_guardian?(_guardian)
          raise NotImplementedError
        end

        def validation_error
          if context.reviewable_id.blank? && !McpAppSetup.private_conversation?(context)
            return(
              error_response(I18n.t("discourse_ai.ai_bot.mcp_tool.private_conversation_required"))
            )
          end

          access_error || check(mcp_arguments, actor_guardian)
        rescue Discourse::InvalidAccess
          error_response(not_allowed_message)
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        def approval_parameters
          redacted = self.class.redacted_approval_parameters.map(&:to_s)
          return super if redacted.blank?

          super.map do |param|
            if redacted.include?(param[:label].to_s) && param[:value].present?
              { label: param[:label], value: "[FILTERED]" }
            else
              param
            end
          end
        end

        def invoke
          approval_error || access_error || perform(mcp_arguments, actor_guardian)
        rescue Discourse::InvalidAccess
          error_response(not_allowed_message)
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        private

        def actor_guardian
          context.user&.guardian || Guardian.new(nil)
        end

        def access_error
          return error_response(unavailable_message) if !self.class.mcp_tool.available?
          if !self.class.authorized_guardian?(actor_guardian)
            return error_response(not_allowed_message)
          end

          nil
        end

        # Only the pending reviewable that holds this call can run it.
        def approval_error
          if context.reviewable_id.blank?
            return error_response(I18n.t("discourse_ai.ai_bot.mcp_tool.approval_required"))
          end

          reviewable = ReviewableAiToolAction.find_by(id: context.reviewable_id)
          tool_names = [self.class.name, self.class::LEGACY_NAME].compact
          target = reviewable&.target
          if !reviewable&.pending? || tool_names.exclude?(target&.tool_name) ||
               parameters.to_h.deep_stringify_keys !=
                 target.tool_parameters.to_h.deep_stringify_keys
            error_response(I18n.t("discourse_ai.ai_bot.mcp_tool.approval_required"))
          end
        end

        def check(arguments, guardian)
          mcp_operation.check!(arguments, guardian:)
          nil
        end

        def perform(arguments, guardian)
          raise NotImplementedError
        end

        def not_allowed_message
          I18n.t("discourse_ai.ai_bot.mcp_tool.not_allowed")
        end

        def unavailable_message
          I18n.t("discourse_ai.ai_bot.mcp_tool.unavailable")
        end
      end
    end
  end
end
