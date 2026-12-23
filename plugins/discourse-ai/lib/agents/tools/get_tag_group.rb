# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetTagGroup < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_get_tag_group"

        def self.signature
          {
            name: name,
            description:
              "Reads one tag group by ID: its tags, parent tag, one-per-topic rule and group permissions. Staff only.",
            json_schema: mcp_json_schema,
          }
        end

        def self.available_for_context?(context)
          !!context&.user&.staff?
        end

        def invoke
          # only the requester can authorize this, never the bot's own account
          mcp_operation.read!(
            mcp_arguments.fetch("tag_group_id"),
            guardian: Guardian.new(context.user),
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.tag_groups.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { tag_group_id: parameters[:tag_group_id] }
        end
      end
    end
  end
end
