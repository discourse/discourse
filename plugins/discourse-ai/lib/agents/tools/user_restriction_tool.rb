# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UserRestrictionTool < Tool
        def validation_error
          return super unless context.reviewable_id && parameters[:approval_user_id].blank?

          error_response(
            I18n.t("discourse_ai.reviewables.ai_tool_action.user_target_reapproval_required"),
          )
        end

        def parameters_for_approval
          super.merge(approval_user_id: target_user&.id)
        end

        private

        def target_user
          username = parameters[:username]
          @target_user ||=
            if context.reviewable_id
              User.find_by(id: parameters[:approval_user_id])
            elsif username.is_a?(String) && username.length.between?(1, 255)
              User.find_by_username(username)
            end
        end
      end
    end
  end
end
