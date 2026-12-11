# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class SetThemeCode < ThemeAdministrationTool
        def self.name
          "discourse_set_theme_code"
        end

        def self.translation_key
          "set_theme_code"
        end

        def self.signature
          signature_from_schema(
            description:
              "Save approved CSS or JavaScript after checking the current theme code revision.",
            input_schema: DiscourseMcp::Tools::SetThemeCode::INPUT_SCHEMA,
          )
        end

        def invoke
          administer_theme do |guardian, args|
            theme =
              ThemeAdministration.set_code!(
                guardian:,
                theme_id: args.fetch("theme_id"),
                expected_code_revision: args.fetch("expected_code_revision"),
                code: args.slice("css", "javascript"),
              )
            {
              theme:
                theme_summary(theme).merge(code_revision: ThemeAdministration.code_revision(theme)),
              verification: {
                saved: true,
                compilation_checked: true,
                browser_verified: false,
              },
            }
          end
        end
      end
    end
  end
end
