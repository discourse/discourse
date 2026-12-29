# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreateTagGroup < McpWriteTool
        MCP_IDENTIFIER = "discourse_create_tag_group"

        def self.signature
          {
            name: name,
            description:
              "Creates a tag group. Needs a person's approval. Tags use ID or name selectors; synonyms resolve to original tags. Name selectors require allow_tag_creation=true and may create tags. permissions maps group IDs to full or readonly; group 0 means everyone. Omitted permissions default to everyone/full. Staff only.",
            json_schema: mcp_json_schema,
          }
        end

        def self.authorized_guardian?(guardian)
          guardian.can_admin_tag_groups?
        end

        protected

        def description_args
          { name: parameters[:name] }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.create!(arguments, guardian:)
        end

        def not_allowed_message
          I18n.t("discourse_ai.ai_bot.tag_groups.errors.write_not_allowed")
        end

        def unavailable_message
          I18n.t("discourse_ai.ai_bot.tag_groups.errors.unavailable")
        end
      end
    end
  end
end
