# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      # An agent tool that runs the same operation as one MCP tool, under the
      # MCP tool's name and input schema.
      class McpTool < Tool
        LEGACY_NAME = nil

        def self.name
          mcp_tool.identifier
        end

        def self.translation_key
          self::LEGACY_NAME
        end

        def self.mcp_tool
          DiscourseMcp.registry.find(:tool, self::MCP_IDENTIFIER)
        end

        def self.available_on_site?
          mcp_tool.available?
        end

        def self.mcp_parameters(*fields)
          schema = mcp_tool.input_schema
          fields.map do |field|
            name = field.to_s
            property = schema.fetch("properties").fetch(name)
            {
              name:,
              **property.slice("type", "description", "enum").symbolize_keys,
              required: schema.fetch("required").include?(name),
            }
          end
        end

        # For inputs that a parameter list can't express, such as objects. Leaves
        # out MCP confirmation fields, which agent approval replaces.
        def self.mcp_json_schema(without: [])
          schema = mcp_tool.input_schema.deep_dup
          without = without.map(&:to_s)
          schema["properties"] = schema.fetch("properties").except(*without)
          schema["required"] = schema.fetch("required", []) - without
          schema
        end

        # The schema that model arguments must match. Usually the schema the model sees.
        def self.arguments_schema
          signature.fetch(:json_schema)
        end

        # Whether the tool cut its result at item boundaries to the limit the bot gave
        # it, so the bot's guard keeps it whole.
        def fitted_result?
          !!@fitted_result
        end

        private

        # The bot's guard cuts a larger result in the middle of its JSON, so a tool that
        # can drop whole items fits its result to this first.
        # Infinite when nothing shortens results. Without the bot, such as in a direct
        # call, this comes from a guard without the bot's output reserve.
        def result_token_limit
          @fitted_result = true
          context&.tool_result_token_limit || result_guard.next_result_limit(0)
        end

        # counted the way the guard counts, so "fits" means the same to both
        def result_tokens(result)
          result_guard.capped_size(result.to_json)
        end

        def result_guard
          # the bot's own guard, so the count stops where its limit does
          context&.tool_result_guard || (@result_guard ||= Completions::ToolResultGuard.new(llm))
        end

        def mcp_operation
          self.class.mcp_tool.implementation
        end

        # The MCP server checks arguments against the schema before a tool runs,
        # but model calls reach the tool unchecked.
        def mcp_arguments
          arguments = parameters.to_h.deep_stringify_keys
          schema = self.class.arguments_schema
          errors = JSONSchemer.schema(schema).validate(arguments).first(5)
          if errors.any?
            # the schema library's own text names missing keys and expected types
            problems = errors.map { |error| error["error"] }.uniq.join("; ")
            raise DiscourseMcp::ToolError,
                  I18n.t("discourse_ai.ai_bot.mcp_tool.invalid_arguments", problems:)
          end
          arguments
        end
      end
    end
  end
end
