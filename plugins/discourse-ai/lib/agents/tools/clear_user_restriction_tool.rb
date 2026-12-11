# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ClearUserRestrictionTool < UserRestrictionTool
        def self.signature
          signature_with_schema(
            description: description,
            parameters: [
              { name: "username", description: "Exact username", type: "string", required: true },
            ],
          )
        end

        def self.requires_approval?
          true
        end

        def self.mandatory_approval?
          true
        end

        def self.attribute_to_approver?
          true
        end

        def validation_error
          if (error = super)
            return error
          end

          error_response(I18n.t("mcp.errors.moderation_user_not_found")) unless target_user
        end

        def parameters_for_approval
          user = target_user
          super.merge(
            approval_restriction:
              (UserModerationActions.restriction_snapshot(user, self.class.operation) if user),
          )
        end

        def invoke
          user = target_user
          return validation_error unless user

          change =
            UserModerationActions.change(
              guardian:,
              user:,
              operation: self.class.operation,
              reviewable_id: context.reviewable_id,
            ) do |locked_user|
              if context.reviewable_id &&
                   parameters[:approval_restriction] !=
                     UserModerationActions.restriction_snapshot(locked_user, self.class.operation)
                raise UserModerationActions::RestrictionChanged
              end
            end
          {
            status: "success",
            username: user.username,
            changed: change.before != change.after,
            suspended: change.after[:suspended],
            silenced: change.after[:silenced],
          }
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.moderation_read.restriction_not_allowed"))
        rescue UserModerationActions::RestrictionChanged
          error_response(I18n.t("discourse_ai.reviewables.ai_tool_action.restriction_changed"))
        rescue UserModerationActions::RestrictionNotApplied
          error_response(I18n.t("mcp.errors.moderation_operation_failed"))
        end

        def description_args
          { username: parameters[:username] }
        end
      end
    end
  end
end
