# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class PerformReviewableAction < McpTool
        MCP_IDENTIFIER = "discourse_perform_reviewable_action"
        LEGACY_NAME = "perform_reviewable_action"

        def self.signature
          {
            name: name,
            description:
              "Performs an action on a review queue item. Use discourse_list_reviewables first to discover available actions for each item. Common actions include: agree_and_keep, agree_and_hide, disagree, ignore_and_do_nothing, delete_and_agree, approve_post, reject_post, approve_user, delete_user.",
            parameters: [
              {
                name: "reviewable_id",
                description: "The ID of the reviewable item to act on",
                type: "integer",
                required: true,
              },
              {
                name: "action_id",
                description:
                  "The action to perform (e.g. agree_and_keep, agree_and_hide, disagree, ignore_and_do_nothing, delete_and_agree, approve_post, reject_post, approve_user, delete_user)",
                type: "string",
                required: true,
              },
              {
                name: "reason",
                description: "Short explanation of why this action is being taken",
                type: "string",
                required: true,
              },
            ],
          }
        end

        def self.automation_context?(context)
          return false if !context

          context.feature_context.key?(:automation_id) ||
            %w[llm_triage llm_tagger ai_report ai_tool_action].include?(context.feature_name)
        end

        def self.available_for_context?(context)
          return false if !super || !context&.user&.guardian&.can_see_review_queue?
          return true if context.reviewable_id.present? || automation_context?(context)

          conversational = context.topic_id.present? || context.channel_id.present?
          !conversational || !!context.private_conversation_for_tools?
        end

        def self.requires_approval?
          false
        end

        def invoke
          if !guardian.can_see_review_queue?
            return(
              error_response(
                I18n.t("discourse_ai.ai_bot.perform_reviewable_action.errors.not_allowed"),
              )
            )
          end

          if context&.reviewable_id.blank? && !self.class.automation_context?(context) &&
               (context&.topic_id.present? || context&.channel_id.present?) &&
               !McpAppSetup.private_conversation?(context)
            return(
              error_response(I18n.t("discourse_ai.ai_bot.mcp_tool.private_conversation_required"))
            )
          end

          if reason.blank?
            return(
              error_response(
                I18n.t("discourse_ai.ai_bot.perform_reviewable_action.errors.no_reason"),
              )
            )
          end

          action_id = parameters[:action_id].to_s
          result =
            mcp_operation.perform!(
              { "reviewable_id" => parameters[:reviewable_id], "action_id" => action_id },
              guardian:,
              actor: acting_user,
              require_confirmation: false,
              private_messages: false,
              # AI tool approvals require a person's decision, not another agent tool call.
              exclude_types: [ReviewableAiToolAction.sti_name],
              decision_automation:,
              note: reason,
              enforce_claim: !self.class.automation_context?(context),
              send_rejection_email: false,
            )

          {
            status: "success",
            message:
              I18n.t(
                "discourse_ai.ai_bot.perform_reviewable_action.success",
                action: action_id,
                reviewable_id: result[:reviewable_id],
              ),
          }
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.perform_reviewable_action.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        def description_args
          { reviewable_id: parameters[:reviewable_id], action: parameters[:action_id] }
        end

        private

        def decision_automation
          return :partial if context.reviewable_id
          return :full if self.class.automation_context?(context)
          :partial if context.feature_name == "bot" && (context.post_id || context.message_id)
        end
      end
    end
  end
end
