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

      def parameters_for_approval
        super.merge(
          approval_previous_reaction: @approval_previous_reaction,
          operation: @approval_operation,
        )
      end

      def approval_parameters
        return super unless @approval_operation

        super +
          [
            {
              label: I18n.t("discourse_reactions.ai_agent.approval_operation"),
              value: I18n.t("discourse_reactions.ai_agent.operations.#{@approval_operation}"),
            },
          ]
      end

      def invoke
        guardian = requester_guardian!
        raise Discourse::InvalidAccess unless self.class.available?

        reaction = parameters[:reaction]
        post = PostReadQuery.by_id(post_id: integer_parameter!(:post_id), guardian:)
        return error_response(I18n.t("mcp.errors.post_not_found")) unless post

        ensure_topic_write_access!(post.topic, guardian)
        ensure_whisper_write_access!(post, guardian)
        unless reaction.is_a?(String) && reaction.length.between?(1, 100)
          return error_response(I18n.t("discourse_reactions.errors.reaction_unavailable"))
        end
        approved = context.reviewable_id.present?
        if approved && !parameters.key?(:approval_previous_reaction)
          return error_response(I18n.t("discourse_reactions.ai_agent.reapproval_required"))
        end
        result =
          PostReaction::Toggle.call(
            guardian:,
            params: {
              post_id: post.id,
              reaction:,
              check_previous_reaction: approved,
              expected_previous_reaction: parameters[:approval_previous_reaction],
              return_current_reaction: true,
            },
          )
        if result.failure?
          return error_response(I18n.t("discourse_reactions.errors.reaction_unavailable"))
        end

        { post_id: post.id, reaction:, active: result.current_reaction == reaction }
      rescue PostReaction::Toggle::StateChanged
        error_response(I18n.t("discourse_reactions.ai_agent.reapproval_required"))
      rescue Discourse::InvalidParameters, Discourse::InvalidAccess
        error_response(I18n.t("mcp.errors.post_not_found"))
      end

      private

      def validate_approval_destinations!(guardian)
        reaction = parameters[:reaction]
        unless self.class.available? && reaction.is_a?(String) &&
                 reaction.length.between?(1, 100) && Reaction.valid?(reaction)
          raise Discourse::NotFound, I18n.t("discourse_reactions.errors.reaction_unavailable")
        end
        post =
          PostReadQuery.by_id(
            post_id: Discourse::Utils.exact_integer(parameters[:post_id]),
            guardian:,
          )
        raise Discourse::NotFound, I18n.t("mcp.errors.post_not_found") unless post

        validate_approval_topic!(post.topic, guardian)
        validate_approval_whisper!(post, guardian)
        @approval_previous_reaction = ReactionManager.reaction_value_for(user: guardian.user, post:)
        @approval_operation =
          if @approval_previous_reaction == reaction
            "remove"
          elsif @approval_previous_reaction
            "replace"
          else
            "add"
          end
      end
    end
  end
end
