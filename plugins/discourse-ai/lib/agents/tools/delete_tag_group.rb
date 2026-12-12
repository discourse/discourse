# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class DeleteTagGroup < TagGroupTool
        def self.name
          "discourse_delete_tag_group"
        end

        def self.translation_key
          "delete_tag_group"
        end

        def self.signature
          schema = DiscourseMcp::Tools::DeleteTagGroup::INPUT_SCHEMA
          signature_from_schema(
            description: "Delete a tag group after approval. Confirm its exact current name.",
            input_schema:
              schema.merge(
                properties: schema.fetch(:properties).except(:confirm),
                required: %w[tag_group_id expected_name],
              ),
          )
        end

        def invoke
          with_group_administration do |guardian, args|
            group = tag_group!(guardian, args.fetch("tag_group_id"))
            TagGroupDestroyer.destroy(guardian, group, expected_name: args.fetch("expected_name"))
            { deleted: true, tag_group_id: group.id }
          end
        rescue TagGroupDestroyer::NameMismatch
          error_response(I18n.t("mcp.errors.tag_group_delete_confirmation"))
        end
      end
    end
  end
end
