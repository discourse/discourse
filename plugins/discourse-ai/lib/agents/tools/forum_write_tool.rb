# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ForumWriteTool < Tool
        def self.requires_approval?
          true
        end

        def requester_only_approval?
          false
        end

        private

        def requester_guardian!
          user = context.user
          raise Discourse::InvalidAccess unless user && User.human_user_id?(user.id)

          current_guardian = context.guardian || user.guardian
          raise Discourse::InvalidAccess unless current_guardian.user == user

          current_guardian
        end

        def ensure_topic_write_access!(topic, guardian)
          return unless restricted_topic?(topic)

          ensure_private_write_context!(guardian)
          if topic.private_message? &&
               !Topic.with_deleted.private_messages_for_user(guardian.user).exists?(id: topic.id)
            raise Discourse::InvalidAccess
          end
        end

        def restricted_topic?(topic)
          topic&.private_message? || topic&.read_restricted_category?
        end

        def ensure_private_write_context!(guardian)
          user = guardian.user
          if context.reviewable_id && context.feature_context[:approval_approver_id] != user.id
            raise Discourse::InvalidAccess
          end
          raise Discourse::InvalidAccess unless private_conversation_for?(user)
        end

        def post_author_fields(user, requested_author)
          if requested_author.present? &&
               !(requested_author.is_a?(String) && user.username.casecmp?(requested_author))
            raise NewPostManager::SubmissionFailed,
                  I18n.t("mcp.errors.author_must_match", username: user.username)
          end

          {
            username: user.username,
            requested_author:,
            author_applied: requested_author.present? ? true : nil,
          }
        end

        def integer_parameter!(name, minimum: 1)
          value = Discourse::Utils.exact_integer(parameters[name])
          raise Discourse::InvalidParameters.new(name) unless value && value >= minimum

          value
        end

        def posting_error(error)
          error_response(error.message.presence || I18n.t("mcp.errors.post_not_created"))
        end
      end
    end
  end
end
