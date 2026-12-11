# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GroupDirectoryReadTool < RequesterOwnedReadTool
        private

        def read_groups
          guardian = requester_guardian!
          result = yield guardian, schema_arguments!
          bounded_read_result(
            result,
            retry_message: I18n.t("discourse_ai.ai_bot.community_tools.result_too_large"),
          )
        rescue Discourse::NotFound
          error_response(I18n.t("mcp.errors.group_not_found"))
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_group_arguments"))
        end

        def visible_group!(guardian, id: nil, name: nil)
          GroupDirectoryQuery.find_visible(guardian, id:, name:) or raise Discourse::NotFound
        end
      end
    end
  end
end
