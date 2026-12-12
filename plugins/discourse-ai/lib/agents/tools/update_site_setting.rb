# frozen_string_literal: true

module DiscourseAi
  module Agents
    module Tools
      class UpdateSiteSetting < SiteAdministrationWriteTool
        def self.name
          "discourse_update_site_setting"
        end

        def self.translation_key
          "update_site_setting"
        end

        def self.signature
          schema = DiscourseMcp::Tools::UpdateSiteSetting::INPUT_SCHEMA
          signature_from_schema(
            description:
              "Set or reset a site setting after approval and check its expected current value.",
            input_schema:
              schema.merge(
                properties: schema.fetch(:properties).except(:confirm_change),
                required: schema.fetch(:required).excluding("confirm_change"),
              ),
          )
        end

        def validation_error
          error = super
          return error if error

          args = schema_arguments!
          setting = SiteSettingAdministration.writable_setting!(args.fetch("setting"))
          value = args.fetch("operation") == "reset_to_default" ? setting[:default] : args["value"]
          ensure_plugin_allows_change!(setting.fetch(:setting), value, requester_guardian!)
          nil
        rescue SiteSettingAdministration::Failure => error
          setting_error(error)
        end

        def invoke
          administer_site do |guardian, args|
            setting_name = args.fetch("setting")
            result =
              SiteSettingAdministration.change!(
                guardian:,
                setting_name:,
                operation: args.fetch("operation"),
                expected_current_value: args.fetch("expected_current_value"),
                confirm_required_setting: args.fetch("confirm_required_setting", false),
                **args.slice("value").symbolize_keys,
              ) { |value| ensure_plugin_allows_change!(setting_name, value, guardian) }
            {
              updated: true,
              setting: setting_name,
              before: result.before[:value],
              after: result.after[:value],
              verified: true,
            }
          end
        rescue SiteSettingAdministration::Failure => error
          setting_error(error)
        end

        private

        def ensure_plugin_allows_change!(setting, value, guardian)
          error =
            ChangeSiteSetting.plugin_veto(
              setting.to_sym,
              SiteSettingAdministration.normalize(value).strip,
              guardian,
            )
          raise SiteSettingAdministration::Failure.new(message: error) if error.present?
        end

        def setting_error(error)
          error_response(
            error.code ? I18n.t("mcp.errors.#{error.code}", **error.details) : error.message,
          )
        end
      end
    end
  end
end
