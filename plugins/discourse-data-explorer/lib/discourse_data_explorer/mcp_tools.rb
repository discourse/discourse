# frozen_string_literal: true

module DiscourseDataExplorer
  module McpTools
    READ_SCOPE = "mcp:data-explorer:read"
    WRITE_SCOPE = "mcp:data-explorer:write"
    SAVED_QUERY_SCHEMA =
      DiscourseMcp::OutputSchema.object(
        id: DiscourseMcp::OutputSchema::INTEGER,
        name: DiscourseMcp::OutputSchema::STRING,
        description: DiscourseMcp::OutputSchema::STRING_OR_NULL,
        group_ids: {
          type: "array",
          items: DiscourseMcp::OutputSchema::INTEGER,
        },
      )

    module Support
      module_function

      def query!(id, guardian:, admin: false)
        guardian.ensure_is_admin! if admin

        query = Query.find(id)
        if query.hidden || (!admin && !guardian.user_can_access_query?(query))
          raise DiscourseMcp::ToolError, I18n.t("discourse_data_explorer.mcp.query_not_found")
        end

        query
      rescue ActiveRecord::RecordNotFound
        raise DiscourseMcp::ToolError, I18n.t("discourse_data_explorer.mcp.query_not_found")
      end

      def validate_fields!(arguments)
        fields = arguments.slice("name", "sql", "description")
        if fields.values.any? { |value| value.include?("\0") } ||
             fields.slice("name", "sql").values.any?(&:blank?)
          raise DiscourseMcp::ToolError, I18n.t("discourse_data_explorer.mcp.invalid_fields")
        end
      end

      def validate_groups!(group_ids)
        return if group_ids.nil?
        unless Group.where(id: group_ids).count == group_ids.uniq.size
          raise DiscourseMcp::ToolError, I18n.t("discourse_data_explorer.mcp.groups_not_found")
        end
      end

      def saved_query_json(query)
        {
          id: query.id,
          name: query.name,
          description: query.description,
          group_ids: query.groups.pluck(:id),
        }
      end

      def log_change(request_context, action, query, arguments:)
        details = {
          query_id: query.id,
          oauth_client_id: request_context.oauth_client_id,
          fields: arguments.keys & %w[name sql description group_ids],
        }
        details[:group_ids] = arguments["group_ids"] if arguments.key?("group_ids")
        StaffActionLogger.new(request_context.user).log_custom(
          "data_explorer_query_#{action}",
          details,
        )
      end

      def parameter_json(parameter)
        {
          identifier: parameter.identifier,
          type: parameter.type.to_s,
          default: parameter.default&.to_s,
          nullable: parameter.nullable,
        }
      end

      def limit(value)
        return SiteSetting.data_explorer_query_result_limit if value.nil?
        return QUERY_RESULT_MAX_LIMIT if value == "ALL"

        value
      end
    end

    class CreateQuery
      REQUIRED_SCOPES = [WRITE_SCOPE].freeze
      OUTPUT_SCHEMA = SAVED_QUERY_SCHEMA

      def self.call(arguments:, request_context:)
        request_context.guardian.ensure_is_admin!
        Support.validate_fields!(arguments)
        Support.validate_groups!(arguments["group_ids"])
        query = nil
        Query.transaction do
          result =
            ::DiscourseDataExplorer::CreateQuery.call(
              guardian: request_context.guardian,
              params: arguments.slice("name", "sql", "description", "group_ids"),
            )
          if result.failure?
            raise DiscourseMcp::ToolError, I18n.t("discourse_data_explorer.mcp.invalid_fields")
          end
          query = result.query
          Support.log_change(request_context, "created", query, arguments:)
        end
        DiscourseMcp::ToolHelpers.text_and_structured(Support.saved_query_json(query))
      end
    end

    class UpdateQuery
      REQUIRED_SCOPES = [WRITE_SCOPE].freeze
      OUTPUT_SCHEMA = SAVED_QUERY_SCHEMA

      def self.call(arguments:, request_context:)
        query =
          Support.query!(arguments.fetch("id"), guardian: request_context.guardian, admin: true)
        query_params = arguments.slice("name", "sql", "description")
        if query_params.empty? && !arguments.key?("group_ids")
          raise DiscourseMcp::ToolError, I18n.t("discourse_data_explorer.mcp.no_changes")
        end
        Support.validate_fields!(arguments)
        Support.validate_groups!(arguments["group_ids"])
        query.with_lock do
          if query.hidden
            raise DiscourseMcp::ToolError, I18n.t("discourse_data_explorer.mcp.query_not_found")
          end
          QueryUpdater.update(query:, query_params:, group_ids: arguments["group_ids"])
          Support.log_change(request_context, "updated", query, arguments:)
        end
        DiscourseMcp::ToolHelpers.text_and_structured(Support.saved_query_json(query))
      end
    end

    class DeleteQuery
      REQUIRED_SCOPES = [WRITE_SCOPE].freeze
      OUTPUT_SCHEMA =
        DiscourseMcp::OutputSchema.object(
          id: DiscourseMcp::OutputSchema::INTEGER,
          deleted: DiscourseMcp::OutputSchema::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        query =
          Support.query!(arguments.fetch("id"), guardian: request_context.guardian, admin: true)
        query.with_lock do
          if query.hidden
            raise DiscourseMcp::ToolError, I18n.t("discourse_data_explorer.mcp.query_not_found")
          end
          QueryDestroyer.destroy(query:)
          Support.log_change(request_context, "deleted", query, arguments:)
        end
        DiscourseMcp::ToolHelpers.text_and_structured(id: query.id, deleted: true)
      end
    end

    class GetQuery
      REQUIRED_SCOPES = [READ_SCOPE].freeze
      PARAMETER_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          identifier: DiscourseMcp::SchemaDefinition.string,
          type: DiscourseMcp::SchemaDefinition.string,
          default: DiscourseMcp::SchemaDefinition.string(nullable: true),
          nullable: DiscourseMcp::SchemaDefinition::BOOLEAN,
        )
      INPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          id: DiscourseMcp::SchemaDefinition.integer(minimum: 1),
        )
      OUTPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          id: DiscourseMcp::SchemaDefinition.integer,
          name: DiscourseMcp::SchemaDefinition.string,
          description: DiscourseMcp::SchemaDefinition.string(nullable: true),
          username: DiscourseMcp::SchemaDefinition.string(nullable: true),
          group_ids:
            DiscourseMcp::SchemaDefinition.array(items: DiscourseMcp::SchemaDefinition.integer),
          last_run_at: DiscourseMcp::SchemaDefinition.string(nullable: true),
          sql: DiscourseMcp::SchemaDefinition.string,
          param_info: DiscourseMcp::SchemaDefinition.array(items: PARAMETER_SCHEMA),
        )

      def self.call(arguments:, request_context:)
        query =
          Support.query!(arguments.fetch("id"), guardian: request_context.guardian, admin: true)

        DiscourseMcp::ToolHelpers.text_and_structured(
          id: query.id,
          name: query.name,
          description: query.description,
          username: query.user&.username,
          group_ids: query.groups.map(&:id),
          last_run_at: query.last_run_at&.iso8601,
          sql: query.sql,
          param_info:
            query.params.uniq(&:identifier).map { |parameter| Support.parameter_json(parameter) },
        )
      end
    end

    class RunQuery
      REQUIRED_SCOPES = [READ_SCOPE].freeze
      INPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          required: ["id"],
          id: DiscourseMcp::SchemaDefinition.integer,
          params: DiscourseMcp::SchemaDefinition::OBJECT,
          limit: {
            anyOf: [
              DiscourseMcp::SchemaDefinition.integer(
                minimum: 1,
                maximum: DiscourseDataExplorer::QUERY_RESULT_MAX_LIMIT,
              ),
              { const: "ALL" },
            ],
          },
          explain: {
            type: "boolean",
            default: false,
          },
        )
      OUTPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          optional: %w[explain relations],
          columns:
            DiscourseMcp::SchemaDefinition.array(items: DiscourseMcp::SchemaDefinition.string),
          rows:
            DiscourseMcp::SchemaDefinition.array(
              items:
                DiscourseMcp::SchemaDefinition.array(items: DiscourseMcp::SchemaDefinition::ANY),
            ),
          result_count: DiscourseMcp::SchemaDefinition.integer,
          duration_ms: {
            type: "number",
          },
          explain: DiscourseMcp::SchemaDefinition.string,
          relations: DiscourseMcp::SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        query = Support.query!(arguments.fetch("id"), guardian: request_context.guardian)
        QueryRunRateLimiter.perform!(query_id: query.id)
        query.record_run!

        result =
          QueryRunner.run(
            query,
            arguments["params"],
            current_user: request_context.user,
            explain: arguments.fetch("explain", false),
            limit: Support.limit(arguments["limit"]),
          )

        if result[:error]
          raise DiscourseMcp::ToolError,
                I18n.t(
                  "discourse_data_explorer.mcp.query_failed",
                  message: QueryErrorFormatter.message(result[:error]),
                )
        end

        output = {
          columns: result[:columns],
          rows: result[:rows],
          result_count: result[:result_count],
          duration_ms: result[:duration],
        }
        output[:explain] = result[:explain] if result[:explain]
        output[:relations] = result[:relations] if result[:relations].present?

        DiscourseMcp::ToolHelpers.text_and_structured(output)
      end
    end
  end
end
