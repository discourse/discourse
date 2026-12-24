# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetCategory < McpCategoryTool
        MCP_IDENTIFIER = "discourse_get_category"
        LEGACY_NAME = "get_category"

        def self.signature
          {
            name: name,
            description:
              "Read a category's settings by ID, including its description, colors, parent, and whether it can be deleted. Use Find category to look up an ID by name or slug.",
            parameters: mcp_parameters(:category_id),
          }
        end

        def self.available_for_context?(context)
          guardian_for(context).present?
        end

        def self.guardian_for(context)
          return if !context&.server_owned_tools || !context.user

          guardian = context.guardian || context.user.guardian
          return if guardian.user&.id != context.user.id || !guardian.can_create_category?

          guardian if McpAppSetup.private_conversation?(context)
        end

        def invoke
          guardian = self.class.guardian_for(context)
          if !guardian
            return error_response(I18n.t("discourse_ai.ai_bot.get_category.errors.not_allowed"))
          end

          category_id = parameters[:category_id]
          minimum_id = self.class.mcp_tool.input_schema.dig("properties", "category_id", "minimum")
          if !category_id.is_a?(Integer) || category_id < minimum_id
            return error_response(I18n.t("discourse_ai.ai_bot.get_category.errors.invalid_id"))
          end

          { category: mcp_operation.read!(category_id, guardian:, require_visibility: true) }
        rescue Discourse::InvalidAccess, DiscourseMcp::ToolError
          error_response(I18n.t("discourse_ai.ai_bot.get_category.errors.not_found"))
        end
      end
    end
  end
end
