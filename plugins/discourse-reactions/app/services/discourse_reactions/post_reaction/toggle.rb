# frozen_string_literal: true

module DiscourseReactions
  module PostReaction
    class Toggle
      include Service::Base
      StateChanged = Class.new(StandardError)

      params do
        attribute :post_id, :integer
        attribute :reaction, :string
        attribute :check_previous_reaction, :boolean, default: false
        attribute :expected_previous_reaction, :string
        attribute :return_current_reaction, :boolean, default: false

        validates :post_id, presence: true
        validates :reaction, presence: true
      end

      model :post
      policy :can_see_post
      policy :reaction_is_valid
      try(Discourse::InvalidAccess) { step :toggle_reaction }

      step :publish_post_acted
      step :publish_reaction_change

      private

      def fetch_post(params:)
        Post.find_by(id: params.post_id)
      end

      def can_see_post(guardian:, post:)
        guardian.can_see?(post)
      end

      def reaction_is_valid(params:)
        DiscourseReactions::Reaction.valid?(params.reaction)
      end

      def build_reaction_manager(params:, guardian:, post:)
        DiscourseReactions::ReactionManager.new(
          reaction_value: params.reaction,
          user: guardian.user,
          post: post,
        )
      end

      def toggle_reaction(params:, guardian:, post:)
        starting_without_reaction =
          !params.check_previous_reaction &&
            build_reaction_manager(params:, guardian:, post:).previous_reaction_value.nil?
        Post.transaction do
          DB.exec(
            "SELECT pg_advisory_xact_lock(hashtextextended(:key, 0))",
            key: "discourse-reactions-toggle-#{guardian.user.id}-#{post.id}",
          )
          reaction_manager = build_reaction_manager(params:, guardian:, post:)
          if params.check_previous_reaction &&
               reaction_manager.previous_reaction_value != params.expected_previous_reaction
            raise StateChanged
          end

          begin
            unless starting_without_reaction && reaction_manager.previous_reaction_value.present?
              Post.transaction(requires_new: true) { reaction_manager.toggle! }
            end
          rescue ActiveRecord::RecordNotUnique
            raise StateChanged if params.check_previous_reaction
            # concurrent unapproved toggles are idempotent from the caller's perspective
          end
          context[:reaction_manager] = reaction_manager
          if params.return_current_reaction
            context[:current_reaction] = ReactionManager.reaction_value_for(
              user: guardian.user,
              post:,
            )
          end
        end
      end

      def publish_post_acted(post:)
        post.publish_change_to_clients!(:acted)
      end

      def publish_reaction_change(post:, reaction_manager:)
        post.publish_message!(
          "/topic/#{post.topic_id}/reactions",
          {
            post_id: post.id,
            reactions: [
              reaction_manager.reaction_value,
              reaction_manager.previous_reaction_value,
            ].compact.uniq,
          },
        )
      end
    end
  end
end
