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
          signature_with_schema(
            description: "Update the requester's own public profile or avatar using their uploads.",
            parameters: [
              {
                name: "username",
                description: "The requester's username",
                type: "string",
                required: true,
              },
              { name: "name", description: "Profile name", type: "string" },
              { name: "bio_raw", description: "Profile biography in Markdown", type: "string" },
              { name: "location", description: "Profile location", type: "string" },
              { name: "website", description: "Profile website", type: "string" },
              { name: "title", description: "Profile title", type: "string" },
              {
                name: "date_of_birth",
                description: "Date of birth in YYYY-MM-DD format",
                type: "string",
              },
              { name: "locale", description: "Preferred site locale", type: "string" },
              {
                name: "profile_background_upload_url",
                description: "Own profile background upload",
                type: "string",
              },
              {
                name: "card_background_upload_url",
                description: "Own card background upload",
                type: "string",
              },
              { name: "upload_id", description: "ID of an owned avatar upload", type: "integer" },
            ],
          )
        end

        def invoke
          guardian = requester_guardian!
          values = parameters.compact
          username = values[:username]
          unless username.is_a?(String) && username.length.between?(1, 60)
            raise Discourse::InvalidParameters
          end

          attributes = values.slice(*UserUpdater::SELF_SERVICE_PROFILE_FIELDS)
          unless attributes.values.all? { |value| value.is_a?(String) }
            raise Discourse::InvalidParameters
          end

          result =
            UserUpdater.update_own_profile!(
              guardian:,
              username:,
              attributes:,
              upload_id: (integer_parameter!(:upload_id) if values.key?(:upload_id)),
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
