# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SiteAdministrationReadTool < RequesterOwnedReadTool
        private

        def read_as_admin
          guardian = requester_guardian!
          guardian.ensure_is_admin!
          result = yield guardian, schema_arguments!
          bounded_read_result(
            result,
            retry_message: I18n.t("discourse_ai.ai_bot.site_administration.result_too_large"),
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.site_administration.invalid_arguments"))
        end
      end
    end
  end
end
