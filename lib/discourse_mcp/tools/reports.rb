# frozen_string_literal: true

module DiscourseMcp
  module Tools
    class ListReports
      REQUIRED_SCOPES = [Scopes::REPORTS_READ].freeze
      INPUT_SCHEMA = SchemaDefinition.object
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          reports: {
            type: "array",
            items:
              SchemaDefinition.object(
                optional: %w[plugin plugin_display_name],
                type: SchemaDefinition::STRING,
                title: SchemaDefinition::STRING,
                description: SchemaDefinition::STRING_OR_NULL,
                description_link: SchemaDefinition::STRING_OR_NULL,
                plugin: SchemaDefinition::STRING,
                plugin_display_name: SchemaDefinition::STRING_OR_NULL,
              ),
          },
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        guardian.ensure_is_staff!
        ToolHelpers.text_and_structured(reports: Reports::ListQuery.call(guardian:))
      end
    end

    class GetReport
      MAX_RANGE_DAYS = 366
      MAX_LIMIT = 50
      REQUIRED_SCOPES = ListReports::REQUIRED_SCOPES
      SCALAR_FILTER_SCHEMA = {
        anyOf: [{ type: "string", maxLength: 250 }, { type: "number" }, SchemaDefinition::BOOLEAN],
      }.freeze
      DATE_SCHEMA = {
        type: "string",
        pattern: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$",
        maxLength: 10,
      }.freeze

      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[report_type],
          report_type: {
            type: "string",
            minLength: 1,
            maxLength: 100,
            pattern: "^[a-z0-9_-]+$",
            not: {
              pattern: "[^a-z0-9_-]",
            },
          },
          start_date: DATE_SCHEMA,
          end_date: DATE_SCHEMA,
          facets: {
            type: "array",
            maxItems: 20,
            items: {
              type: "string",
              minLength: 1,
              maxLength: 50,
            },
          },
          filters: {
            type: "object",
            maxProperties: 20,
            propertyNames: {
              minLength: 1,
              maxLength: 100,
            },
            additionalProperties: {
              anyOf: [
                SCALAR_FILTER_SCHEMA,
                { type: "array", maxItems: 100, items: SCALAR_FILTER_SCHEMA },
              ],
            },
          },
          limit: {
            type: "integer",
            minimum: 1,
            maximum: MAX_LIMIT,
          },
          cache: SchemaDefinition::BOOLEAN,
          include_related_items: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA = SchemaDefinition.object(report: SchemaDefinition::OBJECT)

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        guardian.ensure_is_staff!
        guardian.ensure_is_admin! if arguments["cache"]
        type = arguments.fetch("report_type")
        unless Reports::ListQuery.call(guardian:).any? { |report| report[:type] == type }
          raise ToolError, I18n.t("mcp.errors.report_not_found")
        end

        options = report_options(arguments).merge(guardian:)
        payload = Report.find_cached(type, options) if arguments["cache"]
        unless payload
          report = Report.find(type, options)
          raise ToolError, I18n.t("mcp.errors.report_not_found") unless report
          Report.cache(report) if arguments["cache"] && report.error.blank?
          payload = report.as_json
        end
        error = payload[:error] || payload["error"]
        if error.present?
          key = error.to_s == "timeout" ? "report_timeout" : "report_failed"
          raise ToolError, I18n.t("mcp.errors.#{key}")
        end
        ToolHelpers.text_and_structured(report: payload.as_json)
      end

      def self.report_options(arguments)
        end_date = arguments["end_date"] ? parse_date(arguments["end_date"]) : Date.current
        start_date =
          if arguments["start_date"]
            parse_date(arguments["start_date"])
          else
            end_date - Report.default_days
          end
        if start_date > end_date || (end_date - start_date).to_i >= MAX_RANGE_DAYS
          raise ToolError, I18n.t("mcp.errors.report_date_range", count: MAX_RANGE_DAYS)
        end

        # Reports receive string filter values over HTTP, including booleans and IDs.
        filters =
          arguments
            .fetch("filters", {})
            .transform_values { |value| value.is_a?(Array) ? value.map(&:to_s) : value.to_s }
        {
          start_date: start_date.beginning_of_day,
          end_date: end_date.end_of_day,
          facets: arguments["facets"]&.map(&:to_sym),
          filters: filters.with_indifferent_access,
          limit: arguments["limit"],
          include_related_items: arguments.fetch("include_related_items", false),
          wrap_exceptions_in_test: true,
        }
      end
      private_class_method :report_options

      def self.parse_date(value)
        Date.iso8601(value)
      rescue Date::Error
        raise ToolError, I18n.t("mcp.errors.invalid_date")
      end
      private_class_method :parse_date
    end
  end
end
