# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class ManageGroupOwners < GroupAdministrationTool
        def self.name
          "discourse_manage_group_owners"
        end

        def self.translation_key
          "manage_group_owners"
        end

        def self.mandatory_approval?
          true
        end

        def self.signature
          signature_from_schema(
            description: "Add or remove group owners after approval.",
            input_schema: DiscourseMcp::Tools::ManageGroupOwners::INPUT_SCHEMA,
          )
        end

        def invoke
          administer_groups do |guardian, args|
            group = visible_group!(guardian, args.fetch("group_id"))
            action = args.fetch("action")
            selectors = approved_selectors!(args, guardian:)
            result =
              if action == "add"
                GroupOwnerManager.add(
                  guardian,
                  group,
                  notify_users: args.fetch("notify_users", false),
                  **selectors,
                )
              else
                GroupOwnerManager.remove(guardian, group, **selectors)
              end

            { action:, group_id: group.id, usernames: result[:usernames] }
          end
        rescue GroupMutations::AutomaticGroup => error
          error_response(error.message)
        rescue GroupMutations::UnknownUsers
          error_response(I18n.t("discourse_ai.ai_bot.community_tools.invalid_group_members"))
        end
      end
    end
  end
end
