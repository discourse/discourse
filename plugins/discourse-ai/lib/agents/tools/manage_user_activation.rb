# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ManageUserActivation < RequesterOwnedWriteTool
        def self.name
          "discourse_manage_user_activation"
        end

        def self.translation_key
          "manage_user_activation"
        end

        def self.mandatory_approval?
          true
        end

        def self.signature
          schema = DiscourseMcp::Tools::ManageUserActivation::INPUT_SCHEMA
          signature_from_schema(
            description: "Activate, approve, or deactivate an eligible account after approval.",
            input_schema:
              schema.merge(
                properties: schema.fetch(:properties).except(:confirm),
                required: %w[username action],
              ),
          )
        end

        def validation_error
          if (error = super)
            return error
          end

          args = schema_arguments!
          user = User.find_by_username(args.fetch("username"))
          return error_response(I18n.t("mcp.errors.user_not_found")) unless user

          @approval_user_id = user.id
          nil
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_user_arguments"))
        end

        def parameters_for_approval
          super.merge(approval_user_id: @approval_user_id)
        end

        def invoke
          guardian = requester_guardian!
          guardian.ensure_is_staff!
          args =
            schema_arguments!(
              context.reviewable_id ? parameters.except(:approval_user_id) : parameters,
            )
          user =
            if context.reviewable_id
              User.find_by(id: parameters[:approval_user_id])
            else
              User.find_by_username(args.fetch("username"))
            end
          return error_response(I18n.t("mcp.errors.user_not_found")) unless user

          action = args.fetch("action")
          completed_actions =
            UserActivation.change(
              guardian,
              user,
              action:,
              context: {
                context: "AI Agent user activation",
              },
            )
          user.reload
          {
            success: true,
            username: user.username,
            requested_action: action,
            completed_actions:,
            active: user.active?,
            approved: user.approved?,
          }
        rescue RequesterConversationRequired
          private_write_error
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_user_arguments"))
        rescue UserDeactivator::PendingReview
          error_response(I18n.t("mcp.errors.user_deactivation_pending_review"))
        end
      end
    end
  end
end
