# frozen_string_literal: true

module DiscourseReactions
  module McpTools
    class SetReaction
      REQUIRED_SCOPES = %w[discourse-reactions:write].freeze
      INPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          post_id: DiscourseMcp::SchemaDefinition.integer(minimum: 1),
          reaction: DiscourseMcp::SchemaDefinition.string(min_length: 1, max_length: 100),
        )
      OUTPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          post_id: DiscourseMcp::SchemaDefinition.integer,
          reaction: DiscourseMcp::SchemaDefinition.string,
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

      def self.set!(arguments, guardian:, private_messages: true)
        reaction = arguments.fetch("reaction")
        target_post =
          DiscourseMcp::ToolHelpers.visible_post_for!(arguments.fetch("post_id"), guardian)
        yield target_post if block_given?
        if !private_messages && target_post.topic.private_message?
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.post_not_found")
        end

        DiscourseReactions::PostReaction::Toggle.call(
          params: {
            post_id: target_post.id,
            reaction:,
          },
          guardian:,
        ) do |result|
          on_success { |post:| { post_id: post.id, reaction: } }
          on_model_not_found(:post) do
            raise DiscourseMcp::ToolError, I18n.t("mcp.errors.post_not_found")
          end
          on_failed_policy(:can_see_post) do
            raise DiscourseMcp::ToolError, I18n.t("mcp.errors.post_not_found")
          end
          on_failed_policy(:reaction_is_valid) do
            raise DiscourseMcp::ToolError, I18n.t("discourse_reactions.errors.reaction_unavailable")
          end
          on_exceptions(Discourse::InvalidAccess) { |exception| raise exception }
          on_failure { raise DiscourseMcp::ToolError, result.inspect_steps }
        end
      end
    end
  end
end
