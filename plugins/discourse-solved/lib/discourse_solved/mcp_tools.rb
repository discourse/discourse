# frozen_string_literal: true

module DiscourseSolved
  module McpTools
    class SetSolution
      REQUIRED_SCOPES = %w[discourse-solved:write].freeze
      INPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          post_id: {
            type: "integer",
            minimum: 1,
          },
          accepted: DiscourseMcp::SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          post_id: DiscourseMcp::SchemaDefinition::INTEGER,
          accepted: DiscourseMcp::SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        DiscourseMcp::ToolHelpers.visible_post!(
          arguments.fetch("post_id"),
          request_context,
          access: :write,
        )
        service =
          (
            if arguments.fetch("accepted")
              DiscourseSolved::AcceptAnswer
            else
              DiscourseSolved::UnacceptAnswer
            end
          )
        result =
          service.call(
            params: {
              post_id: arguments.fetch("post_id"),
            },
            guardian: request_context.guardian,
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
