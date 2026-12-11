# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class GetGroup < GroupDirectoryReadTool
        def self.name
          "discourse_get_group"
        end

        def self.translation_key
          "get_group"
        end

        def self.signature
          signature_from_schema(
            description: "Read a visible group by its ID or name.",
            input_schema: DiscourseMcp::Tools::GetGroup::INPUT_SCHEMA,
          )
        end

        def invoke
          read_groups do |guardian, args|
            group = visible_group!(guardian, id: args["id"], name: args["name"])
            {
              group:
                GroupShowSerializer
                  .new(group, scope: guardian, root: false)
                  .as_json
                  .slice(
                    :id,
                    :name,
                    :full_name,
                    :title,
                    :bio_excerpt,
                    :user_count,
                    :public_admission,
                    :public_exit,
                    :allow_membership_requests,
                    :can_see_members,
                    :can_edit_group,
                    :is_group_user,
                    :is_group_owner,
                  ),
            }
          end
        end
      end
    end
  end
end
