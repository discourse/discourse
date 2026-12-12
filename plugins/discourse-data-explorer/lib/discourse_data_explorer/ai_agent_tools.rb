# frozen_string_literal: true

module DiscourseDataExplorer
  module AiAgentTools
    class GetQuery < DiscourseAi::Agents::Tools::SiteAdministrationReadTool
      def self.accepted_options
        super + [option(:include_query_sql, type: :boolean)]
      end

      def self.available?
        SiteSetting.data_explorer_enabled
      end

      def self.name
        "discourse_get_query"
      end

      def self.translation_key
        "get_query"
      end

      def self.signature
        signature_from_schema(
          description: "Read a saved or built-in Data Explorer query as an administrator.",
          input_schema:
            DiscourseMcp::SchemaDefinition.object(id: DiscourseMcp::SchemaDefinition.integer),
        )
      end

      def invoke
        read_as_admin do |guardian, args|
          raise Discourse::InvalidAccess unless self.class.available?

          query = QueryOperations.find_visible!(args.fetch("id"), guardian:, admin: true)
          {
            id: query.id,
            name: query.name,
            description: query.description,
            group_ids: query.groups.pluck(:id),
            sql: (query.sql if options[:include_query_sql]),
            parameters:
              query
                .params
                .uniq(&:identifier)
                .map do |parameter|
                  {
                    identifier: parameter.identifier,
                    type: parameter.type.to_s,
                    nullable: parameter.nullable,
                  }
                end,
          }
        end
      rescue QueryOperations::Failure => error
        error_response(I18n.t("discourse_data_explorer.mcp.#{error.code}", **error.details))
      end
    end

    class RunQuery < DiscourseAi::Agents::Tools::RequesterOwnedReadTool
      def self.available?
        SiteSetting.data_explorer_enabled
      end

      def self.name
        "discourse_run_query"
      end

      def self.translation_key
        "run_query"
      end

      def self.signature
        schema = McpTools::RunQuery::INPUT_SCHEMA
        signature_from_schema(
          description: "Run a saved Data Explorer query the requester is allowed to access.",
          input_schema: schema.merge(properties: schema.fetch(:properties).except(:explain)),
        )
      end

      def invoke
        guardian = requester_guardian!
        return error_response(I18n.t("invalid_access")) unless self.class.available?

        args = schema_arguments!
        result =
          QueryOperations.run(
            id: args.fetch("id"),
            guardian:,
            **args.slice("params", "limit").symbolize_keys,
          )
        payload = {
          columns: result[:columns],
          rows: result[:rows],
          result_count: result[:result_count],
          duration_ms: result[:duration],
        }
        bounded_read_result(
          payload,
          retry_message: I18n.t("discourse_ai.ai_bot.site_administration.result_too_large"),
        )
      rescue QueryOperations::Failure => error
        if error.code == :query_failed
          return error_response(I18n.t("discourse_data_explorer.errors.query_execution_failed"))
        end

        error_response(I18n.t("discourse_data_explorer.mcp.#{error.code}", **error.details))
      rescue Discourse::InvalidAccess
        private_read_error
      rescue Discourse::InvalidParameters
        error_response(I18n.t("discourse_ai.ai_bot.site_administration.invalid_arguments"))
      rescue RateLimiter::LimitExceeded => error
        error_response(error.message)
      end
    end

    class CreateSavedQuery < DiscourseAi::Agents::Tools::SiteAdministrationWriteTool
      def self.available?
        SiteSetting.data_explorer_enabled
      end

      def self.name
        "discourse_create_query"
      end

      def self.translation_key
        "create_query"
      end

      def self.signature
        schema = McpTools::CreateQuery::INPUT_SCHEMA
        signature_from_schema(
          description: "Save a Data Explorer query after approval.",
          input_schema:
            schema.merge(
              properties: schema.fetch(:properties).except(:confirm_save),
              required: schema.fetch(:required).excluding("confirm_save"),
            ),
        )
      end

      def invoke
        administer_site do |guardian, args|
          query = QueryOperations.create!(guardian:, fields: args, audit: { source: "AI Agent" })
          { id: query.id, name: query.name, group_ids: query.groups.pluck(:id) }
        end
      rescue QueryOperations::Failure => error
        error_response(I18n.t("discourse_data_explorer.mcp.#{error.code}", **error.details))
      end
    end

    class UpdateQuery < DiscourseAi::Agents::Tools::SiteAdministrationWriteTool
      def self.available?
        SiteSetting.data_explorer_enabled
      end

      def self.name
        "discourse_update_query"
      end

      def self.translation_key
        "update_query"
      end

      def self.signature
        schema = McpTools::UpdateQuery::INPUT_SCHEMA
        signature_from_schema(
          description: "Save approved changes to a Data Explorer query.",
          input_schema:
            schema.merge(
              properties: schema.fetch(:properties).except(:confirm_save),
              required: schema.fetch(:required).excluding("confirm_save"),
            ),
        )
      end

      def invoke
        administer_site do |guardian, args|
          query =
            QueryOperations.update!(
              id: args.fetch("id"),
              guardian:,
              fields: args.except("id"),
              audit: {
                source: "AI Agent",
              },
            )
          { id: query.id, name: query.name, group_ids: query.groups.pluck(:id) }
        end
      rescue QueryOperations::Failure => error
        error_response(I18n.t("discourse_data_explorer.mcp.#{error.code}", **error.details))
      end
    end

    class DeleteQuery < DiscourseAi::Agents::Tools::SiteAdministrationWriteTool
      def self.available?
        SiteSetting.data_explorer_enabled
      end

      def self.name
        "discourse_delete_query"
      end

      def self.translation_key
        "delete_query"
      end

      def self.signature
        schema = McpTools::DeleteQuery::INPUT_SCHEMA
        signature_from_schema(
          description: "Hide an approved Data Explorer query.",
          input_schema:
            schema.merge(
              properties: schema.fetch(:properties).except(:confirm_delete),
              required: schema.fetch(:required).excluding("confirm_delete"),
            ),
        )
      end

      def invoke
        administer_site do |guardian, args|
          query =
            QueryOperations.delete!(id: args.fetch("id"), guardian:, audit: { source: "AI Agent" })
          { id: query.id, deleted: true }
        end
      rescue QueryOperations::Failure => error
        error_response(I18n.t("discourse_data_explorer.mcp.#{error.code}", **error.details))
      end
    end
  end
end
