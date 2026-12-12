# frozen_string_literal: true

module DiscourseMcp
  module Tools
    class ListAuthoringGuides
      REQUIRED_SCOPES = [Scopes::REPOSITORY_READ].freeze
      INPUT_SCHEMA = SchemaDefinition::EMPTY_INPUT
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          skills: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          theme_guides: SchemaDefinition.array(items: SchemaDefinition.string),
          roots: SchemaDefinition.array(items: SchemaDefinition.string),
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(AuthoringGuides.list(guardian: request_context.guardian))
      end
    end

    class ReadAuthoringGuide
      REQUIRED_SCOPES = [Scopes::REPOSITORY_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[path],
          path: SchemaDefinition.string(min_length: 1, max_length: 1000),
          start_line: SchemaDefinition.integer(minimum: 1),
          max_lines: SchemaDefinition.integer(minimum: 1, maximum: 400),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          path: SchemaDefinition.string,
          content: SchemaDefinition.string,
          start_line: SchemaDefinition.integer,
          total_lines: SchemaDefinition.integer,
          next_line: SchemaDefinition.integer(nullable: true),
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          AuthoringGuides.read(
            guardian: request_context.guardian,
            path: arguments["path"],
            start_line: arguments.fetch("start_line", 1),
            max_lines: arguments.fetch("max_lines", 200),
          ),
        )
      rescue AuthoringGuides::Unavailable
        raise ToolError, I18n.t("mcp.errors.authoring_guide_unavailable")
      end
    end
  end
end
