# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreatePost < ForumWriteTool
        def self.name
          "discourse_create_post"
        end

        def self.translation_key
          "create_post"
        end

        def self.signature
          signature_with_schema(
            description:
              "Reply to a forum topic as the requesting user. For personal messages, use the personal message reply tool.",
            parameters: [
              { name: "topic_id", description: "Topic ID", type: "integer", required: true },
              {
                name: "raw",
                description: "Reply in Discourse Markdown",
                type: "string",
                required: true,
              },
              {
                name: "reply_to_post_number",
                description: "Post number to reply to",
                type: "integer",
              },
              {
                name: "author_username",
                description: "Optional requester username",
                type: "string",
              },
            ],
          )
        end

        def invoke
          guardian = requester_guardian!
          raw = parameters[:raw]
          unless raw.is_a?(String) && raw.length.between?(1, 30_000)
            raise Discourse::InvalidParameters
          end
          author = post_author_fields(guardian.user, parameters[:author_username])
          topic = find_forum_topic(integer_parameter!(:topic_id))
          if !topic || !guardian.can_see?(topic)
            return error_response(I18n.t("mcp.errors.topic_not_found"))
          end

          reply_to_post_number = integer_parameter!(:reply_to_post_number) unless parameters[
            :reply_to_post_number
          ].nil?
          submission =
            NewPostManager.create_reply!(
              guardian:,
              topic:,
              raw:,
              reply_to_post_number:,
              skip_staff_author_pm_membership_sync: true,
            ) do |candidate, parent|
              if candidate.private_message?
                raise Discourse::NotFound, I18n.t("mcp.errors.topic_not_found")
              end
              ensure_reply_parent!(parent, guardian)
              ensure_topic_write_access!(candidate, guardian)
            end
          {
            queued: submission.action == :enqueued,
            id: submission.post&.id,
            topic_id: topic.id,
            post_number: submission.post&.post_number,
            **author,
          }
        rescue NewPostManager::SubmissionFailed => error
          posting_error(error)
        rescue Discourse::NotFound => error
          error_response(error.message)
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.invalid_reply"))
        end

        private

        def validate_approval_destinations!(guardian)
          topic = find_forum_topic(Discourse::Utils.exact_integer(parameters[:topic_id]))
          validate_approval_topic!(topic, guardian)
          guardian.ensure_can_create!(Post, topic)
          validate_approval_reply_parent!(topic, guardian)
        end

        def find_forum_topic(id)
          Topic.where.not(archetype: Archetype.private_message).find_by(id:)
        end
      end
    end
  end
end
