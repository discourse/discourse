# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ListGroups < GroupDirectoryReadTool
        def self.name
          "discourse_list_groups"
        end

        def self.translation_key
          "list_groups"
        end

        def self.signature
          signature_from_schema(
            description: "List groups visible to the requester.",
            input_schema: DiscourseMcp::Tools::ListGroups::INPUT_SCHEMA,
          )
        end

        def invoke
          read_groups do |guardian, args|
            page = args.fetch("page", 0)
            limit = args.fetch("limit", 36)
            result =
              GroupDirectoryQuery.new(
                user: guardian.user,
                guardian:,
                modifier_context: context,
              ).call(
                username: args["username"],
                filter: args["filter"],
                type: args["type"],
                order: args["order"],
                ascending: args.fetch("ascending", true),
                page:,
                limit:,
              )
            member_visibility =
              Group
                .where(id: result.groups.map(&:id))
                .members_visible_groups(
                  guardian.user,
                  nil,
                  include_pseudogroups: true,
                  include_everyone: true,
                )
                .pluck(:id)
                .to_set
            {
              groups:
                result.groups.map do |group|
                  {
                    id: group.id,
                    name: group.name,
                    full_name: group.full_name,
                    public_admission: group.public_admission,
                    allow_membership_requests: group.allow_membership_requests,
                    is_group_user: result.memberships.key?(group.id),
                    user_count: (group.user_count if member_visibility.include?(group.id)),
                  }
                end,
              meta: {
                page:,
                limit:,
                total: result.total,
                has_more: (page + 1) * limit < result.total,
              },
            }
          end
        end
      end
    end
  end
end
