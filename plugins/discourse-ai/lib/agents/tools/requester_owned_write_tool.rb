# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class RequesterOwnedWriteTool < ForumWriteTool
        class RequesterConversationRequired < Discourse::InvalidAccess
        end

        def requester_only_approval?
          true
        end

        def validation_error
          return if requester_guardian!.is_staff?

          error_response(I18n.t("discourse_ai.ai_bot.forum_write.requester_approval_required"))
        rescue RequesterConversationRequired
          private_write_error
        end

        private

        def requester_guardian!
          guardian = super
          ensure_private_write_context!(guardian)
          guardian
        rescue Discourse::InvalidAccess
          raise RequesterConversationRequired
        end

        def private_write_error
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.requester_conversation_required"))
        end
      end
    end
  end
end
