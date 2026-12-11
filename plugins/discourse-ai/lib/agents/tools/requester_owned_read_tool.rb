# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class RequesterOwnedReadTool < ForumReadTool
        private

        def requester_guardian!
          guardian = read_guardian(require_private_conversation: true)
          unless guardian.authenticated? && User.human_user_id?(guardian.user.id)
            raise Discourse::InvalidAccess
          end
          guardian
        end

        def private_read_error
          error_response(I18n.t("discourse_ai.ai_bot.forum_read.requester_conversation_required"))
        end
      end
    end
  end
end
