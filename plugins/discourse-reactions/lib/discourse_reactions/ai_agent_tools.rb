# frozen_string_literal: true

module DiscourseReactions
  module AiAgentTools
    class TogglePostReaction < DiscourseAi::Agents::Tools::ForumWriteTool
      def self.available?
        SiteSetting.discourse_reactions_enabled
      end

      def self.name
        "discourse_toggle_post_reaction"
      end

      def self.translation_key
        "toggle_post_reaction"
      end

      def self.signature
        signature_with_schema(
          description: "Toggle the requester's reaction on a visible post.",
          parameters: [
            { name: "post_id", description: "Post ID", type: "integer", required: true },
            {
              name: "reaction",
              description: "Reaction emoji name",
              type: "string",
              required: true,
            },
          ],
        )
      end

      def invoke
        guardian = requester_guardian!
        raise Discourse::InvalidAccess unless self.class.available?

        reaction = parameters[:reaction]
        post = PostReadQuery.by_id(post_id: integer_parameter!(:post_id), guardian:)
        return error_response(I18n.t("mcp.errors.post_not_found")) unless post

        ensure_topic_write_access!(post.topic, guardian)
        unless reaction.is_a?(String) && reaction.length.between?(1, 100)
          return error_response(I18n.t("discourse_reactions.errors.reaction_unavailable"))
        end
        result = PostReaction::Toggle.call(guardian:, params: { post_id: post.id, reaction: })
        if result.failure?
          return error_response(I18n.t("discourse_reactions.errors.reaction_unavailable"))
        end

        { post_id: post.id, reaction: }
      rescue Discourse::InvalidParameters, Discourse::InvalidAccess
        error_response(I18n.t("mcp.errors.post_not_found"))
      end

      private

      def validate_approval_destinations!(guardian)
        post =
          PostReadQuery.by_id(
            post_id: Discourse::Utils.exact_integer(parameters[:post_id]),
            guardian:,
          )
        raise Discourse::NotFound, I18n.t("mcp.errors.post_not_found") unless post

        validate_approval_topic!(post.topic, guardian)
      end
    end
  end
end
