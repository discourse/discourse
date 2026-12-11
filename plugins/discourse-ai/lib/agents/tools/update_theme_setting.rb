# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateThemeSetting < ThemeAdministrationTool
        def self.name
          "discourse_update_theme_setting"
        end

        def self.translation_key
          "update_theme_setting"
        end

        def self.signature
          signature_from_schema(
            description: "Set or revert one approved theme setting.",
            input_schema: DiscourseMcp::Tools::UpdateThemeSetting::INPUT_SCHEMA,
          )
        end

        def invoke
          administer_theme do |guardian, args|
            name = args.fetch("name")
            if name.match?(SiteSettingAdministration::CREDENTIAL_NAME)
              raise Discourse::InvalidAccess
            end

            ThemeAdministration.update_setting!(
              guardian:,
              theme_id: args.fetch("theme_id"),
              name:,
              options: args.except("theme_id", "name"),
            )
            { name:, updated: true }
          end
        end
      end
    end
  end
end
