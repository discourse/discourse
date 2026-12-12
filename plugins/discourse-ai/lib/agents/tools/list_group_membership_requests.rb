# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListGroupMembershipRequests < GroupDirectoryReadTool
        def self.name
          "discourse_list_group_membership_requests"
        end

        def self.translation_key
          "list_group_membership_requests"
        end

        def self.signature
          signature_from_schema(
            description: "List pending membership requests for a group the requester can edit.",
            input_schema: DiscourseMcp::Tools::ListGroupMembershipRequests::INPUT_SCHEMA,
          )
        end

        def invoke
          read_groups do |guardian, args|
            group = visible_group!(guardian, name: args.fetch("name"))
            offset = args.fetch("offset", 0)
            limit = args.fetch("limit", 50)
            result =
              GroupDirectoryQuery.request_page(
                group,
                guardian:,
                offset:,
                limit:,
                filter: args["filter"],
                ascending: args.fetch("ascending", true),
              )
            {
              requests:
                result.requests.map do |request|
                  {
                    user_id: request.user_id,
                    username: request.user.username,
                    reason: request.reason,
                    requested_at: request.created_at.iso8601,
                  }
                end,
              meta: {
                offset:,
                limit:,
                total: result.total,
                has_more: offset + limit < result.total,
              },
            }
          end
        end
      end
    end
  end
end
