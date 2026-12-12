# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ReplyPrivateMessage < PrivateMessageWriteTool
        def self.name
          "discourse_reply_private_message"
        end

        def self.translation_key
          "reply_private_message"
        end

        def self.signature
          signature_with_schema(
            description:
              "Send a reply to a personal message as the requesting user after approval.",
            parameters: [
              {
                name: "topic_id",
                description: "Personal message topic ID",
                type: "integer",
                required: true,
              },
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

        def validation_error
          error = super
          return error if error

          with_requester do |guardian|
            topic = private_message!(guardian)
            guardian.ensure_can_create!(Post, topic)
            validate_approval_reply_parent!(topic, guardian)
            @approval_audience_group_ids = topic.topic_allowed_groups.pluck(:group_id)
            @approval_audience_user_ids = topic.all_allowed_users.order(:id).pluck(:id)
            nil
          end
        rescue Discourse::NotFound => error
          error_response(error.message)
        end

        def parameters_for_approval
          super.merge(
            approval_audience_group_ids: @approval_audience_group_ids,
            approval_audience_user_ids: @approval_audience_user_ids,
          )
        end

        def invoke
          with_requester do |guardian|
            topic = private_message!(guardian)
            post =
              PrivateMessageActions.reply!(
                guardian:,
                topic:,
                requester_only: true,
                raw: required_text!(:raw, 30_000),
                reply_to_post_number:
                  (
                    unless parameters[:reply_to_post_number].nil?
                      integer_parameter!(:reply_to_post_number)
                    end
                  ),
              ) do |parent, current_topic|
                ensure_reply_parent!(parent, guardian)
                ensure_approval_audience!(current_topic)
              end
            {
              id: post.id,
              topic_id: topic.id,
              post_number: post.post_number,
              reply_to_post_number: post.reply_to_post_number,
              slug: topic.slug,
            }
          end
        rescue Discourse::NotFound => error
          error_response(error.message)
        end

        private

        def ensure_approval_audience!(topic)
          return unless context.reviewable_id

          approved_groups = parameters[:approval_audience_group_ids]
          approved_users = parameters[:approval_audience_user_ids]
          if approved_groups.nil? || approved_users.nil? ||
               topic.topic_allowed_groups.where.not(group_id: approved_groups).exists? ||
               topic.all_allowed_users.where.not(id: approved_users).exists?
            raise PrivateMessageActions::Error.new(
                    "discourse_ai.ai_bot.forum_write.private_message_audience_changed",
                  )
          end
        end
      end
    end
  end
end
