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
              "Reply to a topic as the requesting user. The reply may be queued for moderation.",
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

        def requester_only_approval?
          @requester_only_approval == true
        end

        def validation_error
          guardian = requester_guardian!
          topic = Topic.find_by(id: Discourse::Utils.exact_integer(parameters[:topic_id]))
          if !topic || !guardian.can_see?(topic)
            return error_response(I18n.t("mcp.errors.topic_not_found"))
          end
          @requester_only_approval = restricted_topic?(topic)
          return unless requester_only_approval?

          ensure_topic_write_access!(topic, guardian)
          return if guardian.is_staff?

          error_response(I18n.t("discourse_ai.ai_bot.forum_write.requester_approval_required"))
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        end

        def invoke
          guardian = requester_guardian!
          raw = parameters[:raw]
          unless raw.is_a?(String) && raw.length.between?(1, 30_000)
            raise Discourse::InvalidParameters
          end
          author = post_author_fields(guardian.user, parameters[:author_username])
          topic = Topic.find_by(id: integer_parameter!(:topic_id))
          if !topic || !guardian.can_see?(topic)
            return error_response(I18n.t("mcp.errors.topic_not_found"))
          end

          submission =
            NewPostManager.create_reply!(
              guardian:,
              topic:,
              raw:,
              reply_to_post_number:
                (
                  unless parameters[:reply_to_post_number].nil?
                    integer_parameter!(:reply_to_post_number)
                  end
                ),
            ) { |candidate| ensure_topic_write_access!(candidate, guardian) }
          {
            queued: submission.action == :enqueued,
            id: submission.post&.id,
            topic_id: topic.id,
            post_number: submission.post&.post_number,
            **author,
          }
        rescue NewPostManager::SubmissionFailed => error
          posting_error(error)
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        rescue Discourse::InvalidParameters
          error_response(I18n.t("discourse_ai.ai_bot.forum_write.invalid_reply"))
        end
      end
    end
  end
end
