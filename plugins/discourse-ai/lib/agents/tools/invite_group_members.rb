# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class InviteGroupMembers < GroupAdministrationTool
        def self.name
          "discourse_invite_group_members"
        end

        def self.translation_key
          "invite_group_members"
        end

        def self.mandatory_approval?
          true
        end

        def self.signature
          signature_from_schema(
            description: "Invite people to a group after approval.",
            input_schema: DiscourseMcp::Tools::InviteGroupMembers::INPUT_SCHEMA,
          )
        end

        def invoke
          administer_groups do |guardian, args|
            group = visible_group!(guardian, args.fetch("group_id"))
            result =
              GroupMemberAdder.invite(
                guardian,
                group,
                emails: args.fetch("emails"),
                skip_email: args.fetch("skip_email", false),
              )
            {
              group_id: group.id,
              usernames: result[:usernames],
              invitations_submitted: result[:emails].length,
            }
          end
        rescue GroupMemberAdder::EmailsNotAllowed,
               GroupMemberAdder::TooManyUsers,
               GroupMemberAdder::AlreadyMembers => error
          error_response(error.message)
        rescue ActiveRecord::RecordInvalid
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_group_arguments"))
        end
      end
    end
  end
end
