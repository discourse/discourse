# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ManageGroupMembers < GroupAdministrationTool
        def self.name
          "discourse_manage_group_members"
        end

        def self.translation_key
          "manage_group_members"
        end

        def self.signature
          signature_from_schema(
            description: "Add or remove existing group members.",
            input_schema: DiscourseMcp::Tools::ManageGroupMembers::INPUT_SCHEMA,
          )
        end

        def mandatory_approval?
          super || adding_member_requires_approval?("add")
        end

        def invoke
          administer_groups do |guardian, args|
            group = visible_group!(guardian, args.fetch("group_id"))
            action = args.fetch("action")
            guardian.ensure_can_edit!(group)
            ensure_group_addition_approved!(group) if action == "add"
            selectors = approved_selectors!(args, guardian:)
            result =
              if action == "add"
                GroupMemberAdder.add(
                  guardian,
                  group,
                  notify_users: args["notify_users"],
                  **selectors,
                )
              else
                GroupMemberRemover.remove(guardian, group, **selectors)
              end

            {
              action:,
              group_id: group.id,
              usernames: action == "add" ? result[:added_usernames] : result[:usernames],
              skipped_usernames: result[:skipped_usernames] || [],
              user_count: group.reload.user_count,
            }
          end
        rescue GroupMemberAdder::TooManyUsers, GroupMemberAdder::AlreadyMembers => error
          error_response(error.message)
        rescue GroupMutations::UnknownUsers
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_group_members"))
        end
      end
    end
  end
end
