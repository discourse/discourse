# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class DeleteTagGroup < McpWriteTool
        MCP_IDENTIFIER = "discourse_delete_tag_group"

        def self.signature
          {
            name: name,
            description:
              "Deletes a tag group and its membership, permission and category relationships, including required-tag rules. Tags and topic tags remain. Needs a person's approval. Staff only.",
            json_schema: mcp_json_schema(without: %w[confirm expected_name]),
          }
        end

        def self.authorized_guardian?(guardian)
          guardian.can_admin_tag_groups?
        end

        def approval_parameters
          [tag_group_label, *super].compact
        end

        protected

        def description_args
          { tag_group_id: parameters[:tag_group_id] }
        end

        private

        def perform(arguments, guardian)
          mcp_operation.delete!(arguments, guardian:, require_confirmation: false)
        end

        def tag_group_label
          return if !self.class.authorized_guardian?(actor_guardian)

          name = TagGroup.where(id: parameters[:tag_group_id]).pick(:name)
          { label: "tag group", value: name } if name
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
