# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateTheme < ThemeAdministrationTool
        def self.name
          "discourse_update_theme"
        end

        def self.translation_key
          "update_theme"
        end

        def self.signature
          signature_from_schema(
            description: "Update the approved metadata, relationships, or fields of a theme.",
            input_schema: DiscourseMcp::Tools::UpdateTheme::INPUT_SCHEMA,
          )
        end

        def invoke
          administer_theme do |guardian, args|
            theme =
              ThemeAdministration.update!(
                guardian:,
                theme_id: args.fetch("theme_id"),
                attributes: args.except("theme_id"),
              )
            {
              theme:
                theme_summary(theme).merge(code_revision: ThemeAdministration.code_revision(theme)),
            }
          end
        end
      end
    end
  end
end
