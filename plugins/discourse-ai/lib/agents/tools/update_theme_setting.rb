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

        def validation_error
          error = super
          return error if error

          validate_setting_name!(schema_arguments!.fetch("name"))
        rescue Discourse::InvalidAccess
          error_response(I18n.t("invalid_access"))
        end

        def invoke
          administer_theme do |guardian, args|
            name = args.fetch("name")
            validate_setting_name!(name)

            ThemeAdministration.update_setting!(
              guardian:,
              theme_id: args.fetch("theme_id"),
              name:,
              options: args.except("theme_id", "name"),
            )
            { name:, updated: true }
          end
        end

        private

        def validate_setting_name!(name)
          raise Discourse::InvalidAccess if name.match?(SiteSettingAdministration::CREDENTIAL_NAME)
        end
      end
    end
  end
end
