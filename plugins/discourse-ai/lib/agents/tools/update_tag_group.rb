# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateTagGroup < McpWriteTool
        MCP_IDENTIFIER = "discourse_update_tag_group"

        def self.signature
          {
            name: name,
            description:
              "Updates supplied fields of a tag group, preserving omitted fields. Needs a person's approval. tags replaces all member tags; [] clears them. parent_tag=null clears the parent. permissions replaces the full permission map. Synonyms resolve to original tags. Name selectors require allow_tag_creation=true. Staff only.",
            json_schema: mcp_json_schema,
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
          mcp_operation.update!(arguments, guardian:)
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
