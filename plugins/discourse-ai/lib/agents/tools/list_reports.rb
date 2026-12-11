# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListReports < RequesterOwnedReadTool
        def self.name
          "discourse_list_reports"
        end

        def self.translation_key
          "list_reports"
        end

        def self.signature
          signature_with_schema(
            description: "List site reports available to the requester.",
            parameters: [],
          )
        end

        def invoke
          guardian = requester_guardian!
          guardian.ensure_is_staff!
          bounded_read_result(
            { reports: Reports::ListQuery.call(guardian:) },
            retry_message: I18n.t("discourse_ai.ai_bot.site_administration.result_too_large"),
          )
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        end
      end
    end
  end
end
