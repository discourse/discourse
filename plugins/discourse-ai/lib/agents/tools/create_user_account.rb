# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreateUserAccount < RequesterOwnedWriteTool
        DEFAULT_ACCOUNT_STATE = { "active" => true, "approved" => true }.freeze

        def self.name
          "discourse_create_user_account"
        end

        def self.translation_key
          "create_user_account"
        end

        def self.mandatory_approval?
          true
        end

        def self.signature
          schema = DiscourseMcp::Tools::CreateUser::INPUT_SCHEMA
          signature_from_schema(
            description:
              "Create an account after approval and email password setup instructions. An inactive account activates when the recipient completes password setup.",
            input_schema:
              schema.merge(
                properties: schema.fetch(:properties).except(:password, :invite_code),
                required: %w[username email name],
              ),
          )
        end

        def validation_error
          guardian = requester_guardian!
          guardian.ensure_is_admin!
          schema_arguments!
          super
        rescue RequesterConversationRequired
          private_write_error
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_user_arguments"))
        end

        def approval_parameters
          super(parameters_for_approval)
        end

        def parameters_for_approval
          DEFAULT_ACCOUNT_STATE.merge(parameters.stringify_keys)
        end

        def invoke
          guardian = requester_guardian!
          args = DEFAULT_ACCOUNT_STATE.merge(schema_arguments!)
          user = UserCreator.create_with_generated_password(guardian, args)
          if !user.persisted? || user.errors.present?
            return(
              error_response(
                user.errors.full_messages.to_sentence.presence ||
                  I18n.t("mcp.errors.user_create_failed"),
              )
            )
          end

          {
            created: true,
            user_id: user.id,
            username: user.username,
            active: user.active?,
            approved: user.approved?,
            avatar_updated: args.key?("upload_id"),
          }
        rescue RequesterConversationRequired
          private_write_error
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_user_arguments"))
        rescue UserCreator::UploadNotFound
          error_response(I18n.t("mcp.errors.upload_not_found"))
        end
      end
    end
  end
end
