# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ManageGroupMembership < GroupAdministrationTool
        def self.name
          "discourse_manage_group_membership"
        end

        def self.translation_key
          "manage_group_membership"
        end

        def self.signature
          signature_from_schema(
            description: "Join or leave a group or submit a membership request for the requester.",
            input_schema: DiscourseMcp::Tools::ManageGroupMembership::INPUT_SCHEMA,
          )
        end

        def validation_error
          missing_reason_error || super
        end

        def approval_parameters
          return super unless parameters[:action] == "request"

          super +
            [
              {
                label:
                  I18n.t("discourse_ai.ai_bot.chat_tool_approval.group_membership_request_message"),
                value: reason,
              },
            ]
        end

        def invoke
          if (error = missing_reason_error)
            return error
          end

          administer_groups do |guardian, args|
            group = visible_group!(guardian, args.fetch("group_id"))
            action = args.fetch("action")
            topic_id = nil
            changed =
              case action
              when "join"
                GroupSelfMembership.join(guardian, group)
              when "leave"
                GroupSelfMembership.leave(guardian, group)
              else
                topic_id = GroupMembershipRequester.request(guardian, group, reason).topic_id
                true
              end

            {
              action:,
              group_id: group.id,
              changed:,
              member: group.users.exists?(id: guardian.user.id),
              topic_id:,
            }
          end
        rescue GroupMembershipRequester::AlreadyRequested, RateLimiter::LimitExceeded => error
          error_response(error.message)
        rescue ActiveRecord::RecordInvalid
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_group_arguments"))
        end

        private

        def missing_reason_error
          if parameters[:action] == "request" && reason.blank?
            error_response(I18n.t("mcp.errors.group_request_reason_required"))
          end
        end
      end
    end
  end
end
