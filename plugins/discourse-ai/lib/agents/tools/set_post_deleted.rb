# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SetPostDeleted < McpTool
        MCP_IDENTIFIER = "discourse_post_set_deleted"

        def self.signature
          {
            name: name,
            description:
              "Deletes or recovers a post owned by the requester in a non-PM topic. Personal messages are not supported.",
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
          deleted = arguments.fetch("deleted")
          posts = deleted ? Post.all : Post.with_deleted
          target = posts.find_by(id: arguments.fetch("post_id").to_i, user_id: context.user.id)
          target_topic = target&.topic || Topic.with_deleted.find_by(id: target&.topic_id)
          requester_guardian = context.user.guardian
          if !target || !target_topic || target_topic.private_message? ||
               (deleted && !requester_guardian.can_see?(target_topic))
            return error_response(I18n.t("mcp.errors.post_not_found"))
          end

          allowed =
            if deleted
              requester_guardian.can_delete_post_or_topic?(target)
            else
              requester_guardian.can_recover_post?(target)
            end
          if !allowed
            return error_response(I18n.t("discourse_ai.ai_bot.topic_writes.errors.not_allowed"))
          end

          nil
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        def invoke
          if (error = validation_error)
            return error
          end

          mcp_operation.set!(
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
          target_topic = post_topic
          if !previewable?(target_topic) || !previewable?(post) || target_topic.private_message?
            return super
          end

          label =
            I18n.t(
              "discourse_ai.ai_bot.chat_tool_approval.post_reference",
              topic: target_topic.title,
              number: post.post_number,
            )
          I18n.t(
            "discourse_ai.ai_bot.chat_tool_approval.post_title",
            post: DiscourseAi::AiBot::ChatToolApproval.format_link(label, post.url),
          )
        end

        def approval_changes
          target_topic = post_topic
          if !previewable?(target_topic) || !previewable?(post) || target_topic.private_message?
            return []
          end

          before_state = post.trashed? || post.user_deleted? ? "deleted" : "active"
          after_state = parameters[:deleted] ? "deleted" : "active"
          [
            {
              label: I18n.t("discourse_ai.ai_bot.chat_tool_approval.topic_status_label"),
              before: I18n.t("discourse_ai.ai_bot.chat_tool_approval.topic_states.#{before_state}"),
              after: I18n.t("discourse_ai.ai_bot.chat_tool_approval.topic_states.#{after_state}"),
            },
          ]
        end

        protected

        def description_args
          { post_id: parameters[:post_id], deleted: parameters[:deleted] }
        end

        private

        def post
          @post ||= Post.with_deleted.find_by(id: parameters[:post_id])
        end

        def post_topic
          @post_topic ||= post&.topic || Topic.with_deleted.find_by(id: post&.topic_id)
        end
      end
    end
  end
end
