# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateThemeTranslations < ThemeAdministrationTool
        def self.name
          "discourse_update_theme_translations"
        end

        def self.translation_key
          "update_theme_translations"
        end

        def self.signature
          signature_from_schema(
            description: "Update approved theme translations for one locale.",
            input_schema: DiscourseMcp::Tools::UpdateThemeTranslations::INPUT_SCHEMA,
          )
        end

        def invoke
          administer_theme do |guardian, args|
            locale = args.fetch("locale")
            translations = args.fetch("translations")
            ThemeAdministration.update_translations!(
              guardian:,
              theme_id: args.fetch("theme_id"),
              locale:,
              expected_name: args.fetch("expected_name"),
              changes: translations,
            )
            { locale:, translation_count: translations.size }
          end
        end
      end
    end
  end
end
