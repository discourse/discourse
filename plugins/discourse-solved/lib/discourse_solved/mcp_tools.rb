# frozen_string_literal: true

module DiscourseSolved
  module McpTools
    class SetSolution
      REQUIRED_SCOPES = %w[discourse-solved:write].freeze
      INPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          post_id: DiscourseMcp::SchemaDefinition.integer(minimum: 1),
          accepted: DiscourseMcp::SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          post_id: DiscourseMcp::SchemaDefinition.integer,
          accepted: DiscourseMcp::SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        DiscourseMcp::ToolHelpers.visible_post!(
          arguments.fetch("post_id"),
          request_context,
          access: :write,
        )
        result =
          SolvedTopic.set_solution(
            guardian: request_context.guardian,
            post_id: arguments.fetch("post_id"),
            accepted: arguments.fetch("accepted"),
          )
        raise DiscourseMcp::ToolError, "Unable to change solution" if result.failure?
        DiscourseMcp::ToolHelpers.text_and_structured(
          post_id: arguments.fetch("post_id"),
          accepted: arguments.fetch("accepted"),
        )
      end
    end
  end
end
