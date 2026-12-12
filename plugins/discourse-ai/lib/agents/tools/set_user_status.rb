# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SetUserStatus < RequesterOwnedWriteTool
        def self.name
          "discourse_set_user_status"
        end

        def self.translation_key
          "set_user_status"
        end

        def self.available?
          SiteSetting.enable_user_status
        end

        def self.signature
          signature_with_schema(
            description: "Set or clear the requesting user's status.",
            parameters: [
              { name: "clear", description: "Clear the current status", type: "boolean" },
              { name: "description", description: "Status text", type: "string" },
              { name: "emoji", description: "Status emoji name", type: "string" },
              { name: "ends_at", description: "Optional ISO 8601 end time", type: "string" },
            ],
          )
        end

        def invoke
          guardian = requester_guardian!
          raise Discourse::InvalidAccess unless self.class.available?

          values = parameters.compact
          clear = values.fetch(:clear, false)
          description, emoji, ends_at = values.values_at(:description, :emoji, :ends_at)
          valid_status =
            clear == true ||
              (
                clear == false && short_text?(description) && short_text?(emoji) &&
                  (ends_at.nil? || (ends_at.is_a?(String) && Time.zone.iso8601(ends_at)))
              )
          raise Discourse::InvalidParameters unless valid_status

          guardian.user.update_status!(clear:, description:, emoji:, ends_at:)
          { success: true }
        rescue RequesterConversationRequired
          private_write_error
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters, ArgumentError, ActiveRecord::RecordInvalid
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.invalid_user_status"))
        end

        private

        def short_text?(value)
          value.is_a?(String) && value.length <= 100
        end
      end
    end
  end
end
