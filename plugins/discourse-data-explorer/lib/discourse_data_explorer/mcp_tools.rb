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

    QUERY_PROPERTIES = {
      name: {
        type: "string",
        minLength: 1,
        maxLength: 255,
        pattern: "\\S",
      },
      sql: {
        type: "string",
        minLength: 1,
        maxLength: 100_000,
        pattern: "\\S",
      },
      description: {
        type: "string",
        maxLength: 10_000,
      },
      group_ids: {
        type: "array",
        maxItems: 100,
        uniqueItems: true,
        items: {
          type: "integer",
          minimum: 0,
        },
      },
      confirm_save: {
        const: true,
      },
    }.freeze
    module Support
      module_function

      def saved_query_json(query)
        {
          id: query.id,
          name: query.name,
          description: query.description,
          group_ids: query.groups.pluck(:id),
        }
      end

      def parameter_json(parameter)
        {
          identifier: parameter.identifier,
          type: parameter.type.to_s,
          default: parameter.default&.to_s,
          nullable: parameter.nullable,
        }
      end
    end

    class CreateQuery
      REQUIRED_SCOPES = [WRITE_SCOPE].freeze
      OUTPUT_SCHEMA = SAVED_QUERY_SCHEMA
      INPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          required: %w[name sql confirm_save],
          **QUERY_PROPERTIES,
        )

      def self.call(arguments:, request_context:)
        query =
          QueryOperations.create!(
            guardian: request_context.guardian,
            fields: arguments.slice("name", "sql", "description", "group_ids"),
            audit: {
              oauth_client_id: request_context.oauth_client_id,
            },
          )
        DiscourseMcp::ToolHelpers.text_and_structured(Support.saved_query_json(query))
      rescue QueryOperations::Failure => error
        raise DiscourseMcp::ToolError,
              I18n.t("discourse_data_explorer.mcp.#{error.code}", **error.details)
      end
    end

    class UpdateQuery
      REQUIRED_SCOPES = [WRITE_SCOPE].freeze
      OUTPUT_SCHEMA = SAVED_QUERY_SCHEMA
      INPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          required: %w[id confirm_save],
          **QUERY_PROPERTIES,
          id: {
            type: "integer",
            minimum: 1,
          },
        )

      def self.call(arguments:, request_context:)
        query =
          QueryOperations.update!(
            id: arguments.fetch("id"),
            guardian: request_context.guardian,
            fields: arguments.slice("name", "sql", "description", "group_ids"),
            audit: {
              oauth_client_id: request_context.oauth_client_id,
            },
          )
        DiscourseMcp::ToolHelpers.text_and_structured(Support.saved_query_json(query))
      rescue QueryOperations::Failure => error
        raise DiscourseMcp::ToolError,
              I18n.t("discourse_data_explorer.mcp.#{error.code}", **error.details)
      end
    end

    class DeleteQuery
      REQUIRED_SCOPES = [WRITE_SCOPE].freeze
      OUTPUT_SCHEMA =
        DiscourseMcp::OutputSchema.object(
          id: DiscourseMcp::OutputSchema::INTEGER,
          deleted: DiscourseMcp::OutputSchema::BOOLEAN,
        )
      INPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          id: {
            type: "integer",
            minimum: 1,
          },
          confirm_delete: {
            const: true,
          },
        )

      def self.call(arguments:, request_context:)
        query =
          QueryOperations.delete!(
            id: arguments.fetch("id"),
            guardian: request_context.guardian,
            audit: {
              oauth_client_id: request_context.oauth_client_id,
            },
          )
        DiscourseMcp::ToolHelpers.text_and_structured(id: query.id, deleted: true)
      rescue QueryOperations::Failure => error
        raise DiscourseMcp::ToolError,
              I18n.t("discourse_data_explorer.mcp.#{error.code}", **error.details)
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
          QueryOperations.find_visible!(
            arguments.fetch("id"),
            guardian: request_context.guardian,
            admin: true,
          )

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
      rescue QueryOperations::Failure => error
        raise DiscourseMcp::ToolError,
              I18n.t("discourse_data_explorer.mcp.#{error.code}", **error.details)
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
        result =
          QueryOperations.run(
            id: arguments.fetch("id"),
            guardian: request_context.guardian,
            **arguments.slice("params", "explain", "limit").symbolize_keys,
          )

        output = {
          columns: result[:columns],
          rows: result[:rows],
          result_count: result[:result_count],
          duration_ms: result[:duration],
        }
        output[:explain] = result[:explain] if result[:explain]
        output[:relations] = result[:relations] if result[:relations].present?
        DiscourseMcp::ToolHelpers.text_and_structured(output)
      rescue QueryOperations::Failure => error
        raise DiscourseMcp::ToolError,
              I18n.t("discourse_data_explorer.mcp.#{error.code}", **error.details)
      end
    end
  end
end
