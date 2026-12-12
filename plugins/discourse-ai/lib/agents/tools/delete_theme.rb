# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class DeleteTheme < ThemeAdministrationTool
        def self.name
          "discourse_delete_theme"
        end

        def self.translation_key
          "delete_theme"
        end

        def self.signature
          schema = DiscourseMcp::Tools::DeleteTheme::INPUT_SCHEMA
          signature_from_schema(
            description: "Delete an approved theme with the expected current name.",
            input_schema:
              schema.merge(
                properties: schema.fetch(:properties).except(:confirm),
                required: %w[theme_id expected_name],
              ),
          )
        end

        def invoke
          administer_theme do |guardian, args|
            theme =
              ThemeAdministration.destroy!(
                guardian:,
                theme_id: args.fetch("theme_id"),
                expected_name: args.fetch("expected_name"),
                confirmed: true,
              )
            { theme_id: theme.id, deleted: true }
          end
        end
      end
    end
  end
end
