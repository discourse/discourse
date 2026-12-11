# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ClearUserRestrictionTool < Tool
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
          error_response(I18n.t("mcp.errors.moderation_user_not_found")) unless target_user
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
            )
          {
            status: "success",
            username: user.username,
            changed: change.before != change.after,
            suspended: change.after[:suspended],
            silenced: change.after[:silenced],
          }
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.moderation_read.restriction_not_allowed"))
        rescue UserModerationActions::RestrictionNotApplied
          error_response(I18n.t("mcp.errors.moderation_operation_failed"))
        end

        def description_args
          { username: parameters[:username] }
        end

        private

        def target_user
          username = parameters[:username]
          if username.is_a?(String) && username.length.between?(1, 255)
            User.find_by_username(username)
          end
        end
      end
    end
  end
end
