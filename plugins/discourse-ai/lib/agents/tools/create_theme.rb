# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class CreateTheme < ThemeAdministrationTool
        def self.name
          "discourse_create_theme"
        end

        def self.translation_key
          "create_theme"
        end

        def self.signature
          signature_from_schema(
            description: "Create an approved theme or theme component.",
            input_schema: DiscourseMcp::Tools::CreateTheme::INPUT_SCHEMA,
          )
        end

        def invoke
          administer_theme do |guardian, args|
            theme = ThemeAdministration.create!(guardian:, attributes: args)
            { theme: theme_summary(theme) }
          end
        end
      end
    end
  end
end
