# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetReport < RequesterOwnedReadTool
        def self.name
          "discourse_get_report"
        end

        def self.translation_key
          "get_report"
        end

        def self.signature
          signature_from_schema(
            description: "Read one staff-visible site report for the selected dates and filters.",
            input_schema: DiscourseMcp::Tools::GetReport::INPUT_SCHEMA,
          )
        end

        def invoke
          guardian = requester_guardian!
          guardian.ensure_is_staff!
          options = schema_arguments!.symbolize_keys
          guardian.ensure_is_admin! if options[:cache]
          options[:start_date] = Date.iso8601(options[:start_date]) if options[:start_date]
          options[:end_date] = Date.iso8601(options[:end_date]) if options[:end_date]
          payload = Reports::Read.call(guardian:, **options)
          bounded_read_result(
            { report: payload.as_json },
            retry_message: I18n.t("discourse_ai.ai_bot.site_administration.result_too_large"),
          )
        rescue Reports::Read::Failure => error
          error_response(I18n.t("mcp.errors.#{error.code}", count: Reports::Read::MAX_RANGE_DAYS))
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Date::Error
          error_response(I18n.t("mcp.errors.invalid_date"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.site_administration.invalid_arguments"))
        end
      end
    end
  end
end
