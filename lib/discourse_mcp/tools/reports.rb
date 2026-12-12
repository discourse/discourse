# frozen_string_literal: true

module DiscourseMcp
  module Tools
    class ListReports
      REQUIRED_SCOPES = [Scopes::REPORTS_READ].freeze
      INPUT_SCHEMA = SchemaDefinition.object
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          reports:
            SchemaDefinition.array(
              items:
                SchemaDefinition.object(
                  optional: %w[plugin plugin_display_name],
                  type: SchemaDefinition.string,
                  title: SchemaDefinition.string,
                  description: SchemaDefinition.string(nullable: true),
                  description_link: SchemaDefinition.string(nullable: true),
                  plugin: SchemaDefinition.string,
                  plugin_display_name: SchemaDefinition.string(nullable: true),
                ),
            ),
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        guardian.ensure_is_staff!
        ToolHelpers.text_and_structured(reports: Reports::ListQuery.call(guardian:))
      end
    end

    class GetReport
      MAX_LIMIT = 50
      REQUIRED_SCOPES = ListReports::REQUIRED_SCOPES
      SCALAR_FILTER_SCHEMA = {
        anyOf: [
          SchemaDefinition.string(max_length: 250),
          { type: "number" },
          SchemaDefinition::BOOLEAN,
        ],
      }.freeze
      DATE_SCHEMA =
        SchemaDefinition.string(pattern: "^[0-9]{4}-[0-9]{2}-[0-9]{2}$", max_length: 10).freeze

      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[report_type],
          report_type:
            SchemaDefinition.string(
              min_length: 1,
              max_length: 100,
              pattern: "^[a-z0-9_-]+$",
              not: {
                pattern: "[^a-z0-9_-]",
              },
            ),
          start_date: DATE_SCHEMA,
          end_date: DATE_SCHEMA,
          facets:
            SchemaDefinition.array(
              items: SchemaDefinition.string(min_length: 1, max_length: 50),
              max_items: 20,
            ),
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
                SchemaDefinition.array(items: SCALAR_FILTER_SCHEMA, max_items: 100),
              ],
            },
          },
          limit: SchemaDefinition.integer(minimum: 1, maximum: MAX_LIMIT),
          cache: SchemaDefinition::BOOLEAN,
          include_related_items: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA = SchemaDefinition.object(report: SchemaDefinition::OBJECT)

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        guardian.ensure_is_staff!
        guardian.ensure_is_admin! if arguments["cache"]

        options = arguments.symbolize_keys
        begin
          options[:start_date] = Date.iso8601(options[:start_date]) if options[:start_date]
          options[:end_date] = Date.iso8601(options[:end_date]) if options[:end_date]
        rescue Date::Error
          Reports::Read.ensure_visible!(guardian, options.fetch(:report_type))
          raise ToolError, I18n.t("mcp.errors.invalid_date")
        end
        payload = Reports::Read.call(guardian:, **options)
        ToolHelpers.text_and_structured(report: payload.as_json)
      rescue Reports::Read::Failure => error
        raise ToolError, I18n.t("mcp.errors.#{error.code}", count: Reports::Read::MAX_RANGE_DAYS)
      end
    end
  end
end
