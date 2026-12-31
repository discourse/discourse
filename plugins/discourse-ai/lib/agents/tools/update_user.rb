# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateUser < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_update_user"

        def self.signature
          {
            name: name,
            description:
              "Updates the requester's own profile fields (such as bio, name, location, website, title, date_of_birth, locale, backgrounds, or avatar upload_id).",
            json_schema: mcp_json_schema(without: [:username]),
          }
        end

        def invoke
          mcp_operation.update!(
            mcp_arguments.merge("username" => context.user.username),
            guardian: context.user.guardian,
          )
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.personal_writes.errors.not_allowed"))
        end

        protected

        def description_args
          { username: context.user&.username }
        end
      end
    end
  end
end
