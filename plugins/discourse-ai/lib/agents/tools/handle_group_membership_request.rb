# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class HandleGroupMembershipRequest < GroupAdministrationTool
        def self.name
          "discourse_handle_group_membership_request"
        end

        def self.translation_key
          "handle_group_membership_request"
        end

        def self.signature
          signature_from_schema(
            description: "Approve or deny a pending group membership request.",
            input_schema: DiscourseMcp::Tools::HandleGroupMembershipRequest::INPUT_SCHEMA,
          )
        end

        def invoke
          administer_groups do |guardian, args|
            group = visible_group!(guardian, args.fetch("group_id"))
            guardian.ensure_can_edit!(group)
            user = User.find_by_username(args.fetch("username"))
            return error_response(I18n.t("mcp.errors.user_not_found")) unless user

            action = args.fetch("action")
            accepted = action == "approve"
            GroupMembershipRequestHandler.handle(
              guardian,
              group,
              user,
              accept: accepted,
              require_request: true,
            )
            { group_id: group.id, username: user.username, action:, accepted: }
          end
        rescue GroupMembershipRequestHandler::RequestNotFound
          error_response(I18n.t("mcp.errors.group_membership_request_not_found"))
        end
      end
    end
  end
end
