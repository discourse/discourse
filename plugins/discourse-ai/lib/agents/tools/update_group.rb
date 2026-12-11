# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateGroup < GroupAdministrationTool
        def self.name
          "discourse_update_group"
        end

        def self.translation_key
          "update_group"
        end

        def self.signature
          signature_from_schema(
            description: "Update settings of a group the requester can manage.",
            input_schema: DiscourseMcp::Tools::UpdateGroup::INPUT_SCHEMA,
          )
        end

        def invoke
          administer_groups do |guardian, args|
            group = visible_group!(guardian, args.fetch("group_id"))
            attributes = args.slice(*GroupUpdater.permitted_names(guardian, group:))
            return error_response(I18n.t("mcp.errors.group_update_required")) if attributes.empty?

            if !GroupUpdater.update(
                 guardian,
                 group,
                 attributes,
                 update_existing_users: args["update_existing_users"],
               )
              return(
                error_response(
                  group.errors.full_messages.to_sentence.presence ||
                    I18n.t("mcp.errors.group_update_failed"),
                )
              )
            end

            { group_id: group.id, name: group.reload.name, updated_fields: attributes.keys }
          end
        rescue GroupUpdater::ExistingUsersConfirmationRequired => error
          error_response(
            I18n.t("mcp.errors.group_update_existing_users_required", count: error.user_count),
          )
        end
      end
    end
  end
end
