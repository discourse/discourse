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
        DiscourseMcp::ToolHelpers.text_and_structured(
          set!(arguments, guardian: request_context.guardian) do |post|
            DiscourseMcp::ToolHelpers.ensure_private_message_scope!(
              post.topic,
              request_context,
              access: :write,
            )
          end,
        )
      end

      def self.set!(
        arguments,
        guardian:,
        private_messages: true,
        failure_message: "Unable to change solution"
      )
        post_id = arguments.fetch("post_id")
        accepted = !!arguments.fetch("accepted")
        post = DiscourseMcp::ToolHelpers.visible_post_for!(post_id, guardian)
        yield post if block_given?
        if !private_messages && post.topic.private_message?
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.post_not_found")
        end

        service = accepted ? DiscourseSolved::AcceptAnswer : DiscourseSolved::UnacceptAnswer
        result = service.call(params: { post_id: }, guardian:)
        raise DiscourseMcp::ToolError, failure_message if result.failure?

        { post_id:, accepted: }
      end
    end
  end
end
