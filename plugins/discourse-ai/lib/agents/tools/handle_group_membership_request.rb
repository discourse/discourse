# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class HandleGroupMembershipRequest < GroupAdministrationTool
        def self.name
          "discourse_handle_group_membership_request"
        end

        def mandatory_approval?
          super || adding_member_requires_approval?("approve")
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

        def validation_error
          error = super
          return error if error

          with_request_target do |_guardian, group, user, _action|
            @approval_group_request_id = group.group_requests.where(user_id: user.id).pick(:id)
            unless @approval_group_request_id
              return error_response(I18n.t("mcp.errors.group_membership_request_not_found"))
            end

            @approval_user_id = user.id
            nil
          end
        end

        def parameters_for_approval
          super.merge(
            approval_user_id: @approval_user_id,
            approval_group_request_id: @approval_group_request_id,
          )
        end

        def invoke
          with_request_target do |guardian, group, user, action|
            ensure_group_addition_approved!(group) if action == "approve"
            expected_request_id = parameters[:approval_group_request_id] if context.reviewable_id
            if context.reviewable_id && !expected_request_id
              raise GroupMembershipRequestHandler::RequestNotFound
            end

            result =
              GroupMembershipRequestHandler.handle(
                guardian,
                group,
                user,
                accept: action == "approve",
                require_request: true,
                expected_request_id:,
              )
            { group_id: group.id, username: user.username, action:, **result }
          end
        rescue GroupMembershipRequestHandler::RequestNotFound
          error_response(I18n.t("mcp.errors.group_membership_request_not_found"))
        end

        private

        def with_request_target
          administer_groups do |guardian, args|
            group = visible_group!(guardian, args.fetch("group_id"))
            guardian.ensure_can_edit!(group)
            user =
              if context.reviewable_id
                User.find_by(id: parameters[:approval_user_id])
              else
                User.find_by_username(args.fetch("username"))
              end
            return error_response(I18n.t("mcp.errors.user_not_found")) unless user

            yield guardian, group, user, args.fetch("action")
          end
        end
      end
    end
  end
end
