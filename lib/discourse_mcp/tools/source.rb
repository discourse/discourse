# frozen_string_literal: true

module DiscourseMcp
  module Tools
    SOURCE_MODE =
      SchemaDefinition.string(
        enum: RepositorySource::MODES,
        description:
          "Defaults to committed: the site's reported revision. working_tree explicitly reads current tracked files on disk, including local edits.",
      ).freeze

    class SourceVersion
      REQUIRED_SCOPES = [Scopes::REPOSITORY_READ].freeze
      INPUT_SCHEMA = SchemaDefinition::EMPTY_INPUT
      OUTPUT_SCHEMA = SchemaDefinition.object(source: SchemaDefinition::OBJECT)

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          source: RepositorySource.version(guardian: request_context.guardian),
        )
      rescue RepositorySource::Error => error
        raise ToolError, I18n.t("mcp.errors.#{error.reason}")
      end
    end

    class ReadSource
      REQUIRED_SCOPES = [Scopes::REPOSITORY_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[path],
          path: SchemaDefinition.string(min_length: 1, max_length: 1000),
          mode: SOURCE_MODE,
          start_line: SchemaDefinition.integer(minimum: 1),
          max_lines: SchemaDefinition.integer(minimum: 1, maximum: 400),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          source: SchemaDefinition::OBJECT,
          path: SchemaDefinition.string,
          mode: SchemaDefinition.string,
          content: SchemaDefinition.string,
          start_line: SchemaDefinition.integer,
          total_lines: SchemaDefinition.integer,
          next_line: SchemaDefinition.integer(nullable: true),
          public_url: SchemaDefinition.string(nullable: true),
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          RepositorySource.read_page(
            guardian: request_context.guardian,
            path: arguments["path"],
            mode: arguments.fetch("mode", "committed"),
            start_line: arguments.fetch("start_line", 1),
            max_lines: arguments.fetch("max_lines", 150),
          ),
        )
      rescue RepositorySource::Error => error
        raise ToolError, I18n.t("mcp.errors.#{error.reason}")
      end
    end

    class SearchSource
      REQUIRED_SCOPES = [Scopes::REPOSITORY_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[query],
          query: SchemaDefinition.string(min_length: 3, max_length: 200),
          mode: SOURCE_MODE,
          max_results: SchemaDefinition.integer(minimum: 1, maximum: 50),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          source: SchemaDefinition::OBJECT,
          mode: SchemaDefinition.string,
          matches: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          truncated: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        ToolHelpers.text_and_structured(
          RepositorySource.search(
            guardian: request_context.guardian,
            query: arguments["query"],
            mode: arguments.fetch("mode", "committed"),
            max_results: arguments.fetch("max_results", 20),
          ),
        )
      rescue RepositorySource::Error => error
        raise ToolError, I18n.t("mcp.errors.#{error.reason}")
      end
    end
  end
end
