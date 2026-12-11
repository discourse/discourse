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
              )
            {
              id: post.id,
              topic_id: topic.id,
              post_number: post.post_number,
              reply_to_post_number: post.reply_to_post_number,
              slug: topic.slug,
            }
          end
        end
      end
    end
  end
end
