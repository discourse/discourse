# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetReport < McpTool
        prepend PrivateConversationOnly

        MCP_IDENTIFIER = "discourse_get_report"
        # Gemini's tool schema has no such keywords. The arguments are still checked against them.
        MODEL_UNSUPPORTED_KEYWORDS = %w[not propertyNames].freeze

        def self.signature
          {
            name: name,
            description:
              "Reads one admin report by its type from discourse_list_reports, such as signups or posts. Dates are YYYY-MM-DD and include both ends. The end date defaults to today and the start date to 30 days before the end date, so the default range has 31 days. A range can be at most 366 days. Filters, facets and limit depend on the report. Only administrators can use cache. Reports that can show private messages are not available. Staff only.",
            json_schema: without_unsupported_keywords(mcp_json_schema),
          }
        end

        def self.arguments_schema
          mcp_tool.input_schema
        end

        def self.available_for_context?(context)
          !!context&.user&.staff?
        end

        def self.without_unsupported_keywords(value, property_map: false)
          case value
          when Hash
            # the keys of a properties map are names, not keywords
            kept =
              (
                if property_map
                  value
                else
                  value.reject { |key, _| MODEL_UNSUPPORTED_KEYWORDS.include?(key.to_s) }
                end
              )
            kept.to_h do |key, child|
              [
                key,
                without_unsupported_keywords(
                  child,
                  property_map: !property_map && key.to_s == "properties",
                ),
              ]
            end
          when Array
            value.map { |child| without_unsupported_keywords(child) }
          else
            value
          end
        end
        private_class_method :without_unsupported_keywords

        def invoke
          # private message reads need their own decision
          mcp_operation.read!(mcp_arguments, guardian: context.user.guardian) do
            raise DiscourseMcp::ToolError,
                  I18n.t("discourse_ai.ai_bot.get_report.errors.private_message_report")
          end
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.get_report.errors.not_allowed"))
        rescue DiscourseMcp::ToolError => e
          error_response(e.message)
        end

        protected

        def description_args
          { report_type: parameters[:report_type] }
        end
      end
    end
  end
end
