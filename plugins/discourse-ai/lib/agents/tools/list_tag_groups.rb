# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListTagGroups < RequesterOwnedReadTool
        def self.name
          "discourse_list_tag_groups"
        end

        def self.translation_key
          "list_tag_groups"
        end

        def self.signature
          signature_from_schema(
            description: "List tag groups and permissions visible to staff.",
            input_schema: DiscourseMcp::Tools::ListTagGroups::INPUT_SCHEMA,
          )
        end

        def invoke
          guardian = requester_guardian!
          guardian.ensure_can_admin_tag_groups!
          args = schema_arguments!
          limit = args.fetch("limit", 100)
          groups = TagGroup.page_for_staff(guardian, limit:, offset: args.fetch("offset", 0))
          bounded_read_result(
            {
              tag_groups:
                groups
                  .first(limit)
                  .map { |group| TagGroupSerializer.new(group, root: false).as_json },
              has_more: groups.length > limit,
            },
            retry_message: I18n.t("discourse_ai.ai_bot.forum_read.reduce_limit"),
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
