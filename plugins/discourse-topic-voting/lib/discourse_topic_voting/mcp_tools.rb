# frozen_string_literal: true

module DiscourseTopicVoting
  module McpTools
    class SetVote
      REQUIRED_SCOPES = %w[discourse-topic-voting:write].freeze
      INPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          topic_id: DiscourseMcp::SchemaDefinition.integer(minimum: 1),
          voted: DiscourseMcp::SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        DiscourseMcp::SchemaDefinition.object(
          topic_id: DiscourseMcp::SchemaDefinition.integer,
          voted: DiscourseMcp::SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        DiscourseMcp::ToolHelpers.text_and_structured(
          set!(arguments, guardian: request_context.guardian),
        )
      end

      def self.set!(arguments, guardian:, private_messages: true)
        raise Discourse::InvalidAccess if !SiteSetting.topic_voting_enabled

        voted = arguments.fetch("voted")
        raise Discourse::InvalidParameters.new(:voted) if [true, false].exclude?(voted)

        topic_id = arguments.fetch("topic_id")
        topic = Topic.find_by(id: topic_id)
        if topic.blank? || !guardian.can_see?(topic) ||
             (!private_messages && topic.private_message?)
          raise DiscourseMcp::ToolError, I18n.t("mcp.errors.topic_not_found")
        end

        if !topic.can_vote? || topic.closed? || topic.archived?
          raise DiscourseMcp::ToolError, I18n.t("topic_voting.errors.unable_to_change_vote")
        end

        service = voted ? DiscourseTopicVoting::Votes::Cast : DiscourseTopicVoting::Votes::Remove
        result = service.call(params: { topic_id: }, guardian:)
        if result.failure?
          raise DiscourseMcp::ToolError, I18n.t("topic_voting.errors.unable_to_change_vote")
        end
        { topic_id:, voted: }
      end
    end
  end
end
