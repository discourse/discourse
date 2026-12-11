# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListGroupMembers < GroupDirectoryReadTool
        def self.name
          "discourse_list_group_members"
        end

        def self.translation_key
          "list_group_members"
        end

        def self.signature
          signature_from_schema(
            description: "List members of a group the requester can inspect.",
            input_schema: DiscourseMcp::Tools::ListGroupMembers::INPUT_SCHEMA,
          )
        end

        def invoke
          read_groups do |guardian, args|
            group = visible_group!(guardian, name: args.fetch("name"))
            offset = args.fetch("offset", 0)
            limit = args.fetch("limit", 50)
            result =
              GroupDirectoryQuery.member_page(
                group,
                guardian:,
                offset:,
                limit:,
                filter: args["filter"],
                order: args.fetch("order", "username"),
                ascending: args.fetch("ascending", true),
              )
            {
              members:
                result.users.map do |user|
                  member = result.memberships.fetch(user.id)
                  {
                    id: user.id,
                    username: user.username,
                    owner: member.owner,
                    added_at: member.created_at.iso8601,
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
