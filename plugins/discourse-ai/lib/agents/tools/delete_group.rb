# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class DeleteGroup < GroupAdministrationTool
        def self.name
          "discourse_delete_group"
        end

        def self.translation_key
          "delete_group"
        end

        def self.mandatory_approval?
          true
        end

        def self.signature
          schema = DiscourseMcp::Tools::DeleteGroup::INPUT_SCHEMA
          signature_from_schema(
            description: "Delete a group after approval and confirm its exact current name.",
            input_schema:
              schema.merge(
                properties: schema.fetch(:properties).except(:confirm),
                required: %w[group_id expected_name],
              ),
          )
        end

        def invoke
          administer_groups do |guardian, args|
            group = visible_group!(guardian, args.fetch("group_id"))
            GroupDestroyer.destroy(guardian, group, expected_name: args.fetch("expected_name"))
            { deleted: true, group_id: group.id }
          end
        rescue GroupDestroyer::NameMismatch
          error_response(I18n.t("mcp.errors.group_delete_name_mismatch"))
        rescue GroupMutations::AutomaticGroup => error
          error_response(error.message)
        end
      end
    end
  end
end
