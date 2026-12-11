# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class InviteToPrivateMessage < PrivateMessageWriteTool
        def self.name
          "discourse_invite_to_private_message"
        end

        def self.translation_key
          "invite_to_private_message"
        end

        def self.signature
          signature_with_schema(
            description:
              "Invite one user, group, or email address to a personal message after approval.",
            parameters: [
              {
                name: "topic_id",
                description: "Personal message topic ID",
                type: "integer",
                required: true,
              },
              { name: "username", description: "Username to invite", type: "string" },
              { name: "group_name", description: "Group to invite", type: "string" },
              { name: "email_address", description: "Email address to invite", type: "string" },
              {
                name: "notify_group_members",
                description: "Whether to notify invited group members",
                type: "boolean",
              },
              {
                name: "custom_message",
                description: "Text for an email invitation",
                type: "string",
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
            result =
              PrivateMessageActions.invite!(
                guardian:,
                topic:,
                requester_only: true,
                username: (required_text!(:username, 60) unless parameters[:username].nil?),
                group_name: (required_text!(:group_name, 100) unless parameters[:group_name].nil?),
                email_address: email_address,
                notify_group_members: notify_group_members,
                custom_message:
                  (required_text!(:custom_message, 3_000) unless parameters[:custom_message].nil?),
              )
            { topic_id: topic.id, **invitation_json(result) }
          end
        end

        private

        def email_address
          value = parameters[:email_address]
          unless value.nil? || valid_email?(value)
            raise Discourse::InvalidParameters.new(:email_address)
          end
          value
        end

        def notify_group_members
          value = parameters[:notify_group_members]
          if [nil, true, false].exclude?(value)
            raise Discourse::InvalidParameters.new(:notify_group_members)
          end
          value
        end

        def invitation_json(result)
          case result.type
          when :group
            {
              recipient_type: "group",
              status: "added",
              group: result.recipient.slice(:id, :name, :full_name),
              notifications_requested: result.notifications_requested,
            }
          when :user
            user = result.recipient
            {
              recipient_type: "user",
              status: "added",
              user: {
                id: user.id,
                username: user.username,
                name: SiteSetting.enable_names? ? user.name : nil,
              },
            }
          when :email
            {
              recipient_type: "email",
              status: "submitted",
              participant_added: false,
              outcome_confirmed: false,
            }
          end
        end
      end
    end
  end
end
