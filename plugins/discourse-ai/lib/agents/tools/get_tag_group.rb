# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetTagGroup < RequesterOwnedReadTool
        def self.name
          "discourse_get_tag_group"
        end

        def self.translation_key
          "get_tag_group"
        end

        def self.signature
          signature_from_schema(
            description: "Read one staff-visible tag group and its permissions.",
            input_schema: DiscourseMcp::Tools::GetTagGroup::INPUT_SCHEMA,
          )
        end

        def invoke
          guardian = requester_guardian!
          guardian.ensure_can_admin_tag_groups!
          group = TagGroup.find_by(id: schema_arguments!.fetch("tag_group_id"))
          return error_response(I18n.t("mcp.errors.tag_group_not_found")) unless group

          bounded_read_result(
            { tag_group: TagGroupSerializer.new(group, root: false).as_json },
            retry_message: I18n.t("discourse_ai.ai_bot.community_tools.result_too_large"),
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_tag_group_arguments"))
        end
      end
    end
  end
end
