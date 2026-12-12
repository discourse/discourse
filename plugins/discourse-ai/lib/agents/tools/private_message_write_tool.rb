# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class PrivateMessageWriteTool < RequesterOwnedWriteTool
        def self.mandatory_approval?
          true
        end

        private

        def with_requester
          guardian = requester_guardian!
          post_author_fields(guardian.user, parameters[:author_username])
          yield guardian
        rescue PrivateMessageReadQuery::MessageNotFound
          error_response(I18n.t("mcp.errors.private_message_not_found"))
        rescue PrivateMessageActions::Error => error
          error_response(I18n.t(error.translation_key, **error.details))
        rescue NewPostManager::SubmissionFailed => error
          posting_error(error)
        rescue ActiveRecord::RecordNotSaved, Topic::UserExists, Topic::NotAllowed => error
          error_response(error.message)
        rescue RequesterConversationRequired
          private_write_error
        rescue Discourse::InvalidAccess
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.private_message_not_allowed"))
        rescue ActiveRecord::RecordInvalid
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.invalid_private_message"))
        rescue RateLimiter::LimitExceeded => error
          error_response(error.message)
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.invalid_private_message"))
        end

        def private_message!(guardian)
          PrivateMessageReadQuery.new(guardian:, requester_only: true).find(
            topic_id: integer_parameter!(:topic_id),
          )
        end

        def required_text!(name, limit)
          value = parameters[name]
          unless value.is_a?(String) && value.length.between?(1, limit)
            raise Discourse::InvalidParameters.new(name)
          end

          value
        end

        def valid_email?(value)
          value.is_a?(String) && URI::MailTo::EMAIL_REGEXP.match?(value)
        end
      end
    end
  end
end
