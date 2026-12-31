# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateTopic < McpTool
        MCP_IDENTIFIER = "discourse_update_topic"

        def self.signature
          {
            name: name,
            description:
              "Updates a non-PM topic's title, category, tags, or featured link as the requester. Omit unchanged fields. Personal messages are not supported.",
            json_schema: mcp_json_schema,
          }
        end

        def self.requires_approval?
          true
        end

        def validation_error
          if !context&.user.is_a?(User) || !context.user.human?
            return error_response(I18n.t("discourse_ai.ai_bot.topic_writes.errors.not_allowed"))
          end

          arguments = mcp_arguments
          target = Topic.find_by(id: arguments.fetch("topic_id"))
          requester_guardian = context.user.guardian
          if !target || !requester_guardian.can_see?(target) || target.private_message?
            return error_response(I18n.t("mcp.errors.topic_not_found"))
          end

          if !requester_guardian.can_edit?(target)
            return error_response(I18n.t("discourse_ai.ai_bot.topic_writes.errors.not_allowed"))
          end

          if arguments.key?("category_id") &&
               arguments["category_id"].to_i != target.category_id.to_i
            dest = Category.find_by(id: arguments["category_id"])
            if dest.blank? || !requester_guardian.can_see_category?(dest) ||
                 !requester_guardian.can_move_topic_to_category?(dest)
              return error_response(I18n.t("discourse_ai.ai_bot.topic_writes.errors.not_allowed"))
            end
          end

          nil
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        def invoke
          if (error = validation_error)
            return error
          end

          mcp_operation.update!(
            mcp_arguments,
            guardian: context.user.guardian,
            private_messages: false,
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.topic_writes.errors.not_allowed"))
        rescue RateLimiter::LimitExceeded => e
          error_response(e.description)
        rescue Discourse::InvalidParameters, DiscourseMcp::ToolError => e
          error_response(e.message)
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

          changes = []
          if parameters[:title].present?
            changes << {
              label: I18n.t("discourse_ai.ai_bot.chat_tool_approval.post_topic_title_label"),
              before: topic.title,
              after: parameters[:title],
            }
          end
          if parameters.key?(:category_id)
            new_category = Category.find_by(id: parameters[:category_id])
            if new_category && guardian.can_see_category?(new_category)
              changes << {
                label: I18n.t("discourse_ai.ai_bot.chat_tool_approval.topic_category_label"),
                before: topic.category&.name.to_s,
                after: new_category.name,
              }
            end
          end
          changes
        end

        protected

        def description_args
          { topic_id: parameters[:topic_id] }
        end

        private

        def topic
          @topic ||= Topic.find_by(id: parameters[:topic_id])
        end
      end
    end
  end
end
