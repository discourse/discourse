# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ModerationReadTool < ForumReadTool
        def self.accepted_options
          [option(:include_private_messages, type: :boolean)]
        end

        private

        def moderation_guardian!
          requester = context.user
          guardian = context.guardian || requester&.guardian
          unless requester&.human? && guardian.user == requester &&
                   private_conversation_for?(requester)
            raise Discourse::InvalidAccess
          end

          guardian.ensure_can_see_review_queue!
          guardian
        end

        def reviewable_scope(scope, guardian)
          scope = scope.where.not(type: ReviewableAiToolAction.sti_name)
          allow_private = options[:include_private_messages]
          scope = scope.excluding_private_conversations(allow_private ? guardian.user : nil)
          chat_types = [ReviewableAiChatMessage.sti_name]
          chat_types << ::Chat::ReviewableMessage.sti_name if defined?(::Chat::ReviewableMessage)
          forum = scope.where.not(type: chat_types)
          return forum unless defined?(::Chat::ChannelFetcher)

          channels = ::Chat::ChannelFetcher.allowed_channels(guardian)
          channels = channels.where.not(chatable_type: "DirectMessage") unless allow_private
          messages = ::Chat::Message.with_deleted.where(chat_channel_id: channels.select(:id))
          forum.or(
            scope.where(
              type: chat_types,
              target_type: ::Chat::Message.polymorphic_name,
              target_id: messages.select(:id),
            ),
          )
        end

        def not_allowed
          error_response(I18n.t("discourse_ai.ai_bot.moderation_read.not_allowed"))
        end
      end
    end
  end
end
