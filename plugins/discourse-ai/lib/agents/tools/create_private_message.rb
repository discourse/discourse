# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreatePrivateMessage < PrivateMessageWriteTool
        MCP_IDENTIFIER = "discourse_create_private_message"

        def self.signature
          {
            name: name,
            description:
              "Creates a new personal message from the requester to one or more users, groups, or email addresses.",
            json_schema: mcp_json_schema(without: [:author_username]),
          }
        end

        protected

        def description_args
          { title: parameters[:title] }
        end

        private

        def perform(arguments)
          mcp_operation.create!(
            arguments,
            guardian: context.user.guardian,
            custom_fields: bypass_ai_reply_custom_fields,
          )
        end
      end
    end
  end
end
