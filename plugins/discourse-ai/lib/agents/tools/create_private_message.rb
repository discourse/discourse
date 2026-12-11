# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreatePrivateMessage < PrivateMessageWriteTool
        def self.name
          "discourse_create_private_message"
        end

        def self.translation_key
          "create_private_message"
        end

        def self.signature
          signature_with_schema(
            description: "Send a new personal message as the requesting user after approval.",
            parameters: [
              { name: "title", description: "Message subject", type: "string", required: true },
              {
                name: "raw",
                description: "Message content in Discourse Markdown",
                type: "string",
                required: true,
              },
              {
                name: "usernames",
                description: "Recipient usernames",
                type: "array",
                item_type: "string",
              },
              {
                name: "group_names",
                description: "Recipient group names",
                type: "array",
                item_type: "string",
              },
              {
                name: "email_addresses",
                description: "Recipient email addresses",
                type: "array",
                item_type: "string",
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
            usernames = recipients!(:usernames, 60)
            group_names = recipients!(:group_names, 100)
            email_addresses = recipients!(:email_addresses, 254)
            unless email_addresses.all? { |address| valid_email?(address) }
              raise Discourse::InvalidParameters.new(:email_addresses)
            end
            post =
              PrivateMessageActions.create!(
                guardian:,
                title: required_text!(:title, 300),
                raw: required_text!(:raw, 30_000),
                usernames:,
                group_names:,
                email_addresses:,
              )
            {
              id: post.id,
              topic_id: post.topic_id,
              post_number: post.post_number,
              slug: post.topic.slug,
              title: post.topic.title,
            }
          end
        end

        private

        def recipients!(name, limit)
          values = parameters.fetch(name, [])
          unless values.is_a?(Array) && values.length <= 100 &&
                   values.all? { |value| value.is_a?(String) && value.length.between?(1, limit) }
            raise Discourse::InvalidParameters.new(name)
          end
          values
        end
      end
    end
  end
end
