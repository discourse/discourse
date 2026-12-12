# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateUser < RequesterOwnedWriteTool
        def self.name
          "discourse_update_user"
        end

        def self.translation_key
          "update_user"
        end

        def self.signature
          signature_from_schema(
            description: "Update the requester's own public profile or avatar using their uploads.",
            input_schema: DiscourseMcp::Tools::UpdateUser::INPUT_SCHEMA,
          )
        end

        def validation_error
          error = super
          return error if error

          schema_arguments!
          nil
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.invalid_profile_update"))
        end

        def invoke
          guardian = requester_guardian!
          values = schema_arguments!.symbolize_keys

          result =
            UserUpdater.update_own_profile!(
              guardian:,
              username: values.fetch(:username),
              attributes: values,
              upload_id: values[:upload_id],
            )
          {
            success: true,
            username: result.user.username,
            updated_fields: result.fields,
            avatar_updated: result.avatar_updated,
          }
        rescue RequesterConversationRequired
          private_write_error
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue UserUpdater::OwnProfileUpdateFailed => error
          error_response(error.code ? I18n.t("mcp.errors.#{error.code}") : error.message)
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.invalid_profile_update"))
        end
      end
    end
  end
end
