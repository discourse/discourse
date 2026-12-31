# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SetTopicPin < McpTool
        MCP_IDENTIFIER = "discourse_set_topic_pin"

        def self.signature
          {
            name: name,
            description:
              "Pins a non-PM topic in its category, pins it globally, or unpins it. Personal messages are not supported.",
            json_schema: mcp_json_schema,
          }
        end

        def self.requires_approval?
          true
        end

        def validation_error
          arguments = mcp_arguments
          target = Topic.find_by(id: arguments.fetch("topic_id"))
          if !target || !guardian.can_see?(target) || target.private_message?
            return error_response(I18n.t("mcp.errors.topic_not_found"))
          end

          nil
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        def invoke
          if (error = validation_error)
            return error
          end

          mcp_operation.set!(mcp_arguments, guardian:, actor: acting_user, private_messages: false)
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.topic_writes.errors.not_allowed"))
        rescue Discourse::InvalidParameters, DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        def description_args
          { topic_id: parameters[:topic_id], mode: parameters[:mode] }
        end

        def approval_title
          return super if !previewable?(topic) || topic.private_message?

          I18n.t(
            "discourse_ai.ai_bot.chat_tool_approval.topic_title",
            topic: DiscourseAi::AiBot::ChatToolApproval.format_link(topic.title, topic.url),
          )
        end

        def approval_changes
          return [] if !previewable?(topic) || topic.private_message?

          before_state =
            if topic.pinned_globally?
              "pinned_globally"
            elsif topic.pinned_at.present?
              "pinned"
            else
              "unpinned"
            end
          after_state =
            case parameters[:mode]
            when "global"
              "pinned_globally"
            when "category"
              "pinned"
            else
              "unpinned"
            end

          [
            {
              label: I18n.t("discourse_ai.ai_bot.chat_tool_approval.topic_status_label"),
              before: I18n.t("discourse_ai.ai_bot.chat_tool_approval.pin_states.#{before_state}"),
              after: I18n.t("discourse_ai.ai_bot.chat_tool_approval.pin_states.#{after_state}"),
            },
          ]
        end

        def approval_parameters
          []
        end

        private

        def topic
          @topic ||= Topic.find_by(id: parameters[:topic_id])
        end
      end
    end
  end
end
