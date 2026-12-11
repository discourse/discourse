# frozen_string_literal: true

module DiscourseTopicVoting
  module AiAgentTools
    class SetTopicVote < DiscourseAi::Agents::Tools::ForumWriteTool
      def self.available?
        SiteSetting.topic_voting_enabled
      end

      def self.name
        "discourse_set_topic_vote"
      end

      def self.translation_key
        "set_topic_vote"
      end

      def self.signature
        signature_with_schema(
          description: "Cast or remove the requester's vote on a topic.",
          parameters: [
            { name: "topic_id", description: "Topic ID", type: "integer", required: true },
            { name: "voted", description: "Cast the vote", type: "boolean", required: true },
          ],
        )
      end

      def invoke
        guardian = requester_guardian!
        raise Discourse::InvalidAccess unless self.class.available?

        voted = parameters[:voted]
        topic = Topic.find_by(id: integer_parameter!(:topic_id))
        unless topic && [true, false].include?(voted) && guardian.can_see?(topic)
          return error_response(I18n.t("discourse_ai.ai_bot.bundled_tools.vote_failed"))
        end
        ensure_topic_write_access!(topic, guardian)
        result = Vote.set_for_topic(guardian:, topic_id: topic.id, voted:)
        if result.failure?
          return error_response(I18n.t("discourse_ai.ai_bot.bundled_tools.vote_failed"))
        end

        { topic_id: topic.id, voted: }
      rescue Discourse::InvalidParameters, Discourse::InvalidAccess
        error_response(I18n.t("discourse_ai.ai_bot.bundled_tools.vote_failed"))
      end
    end
  end
end
