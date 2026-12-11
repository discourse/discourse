# frozen_string_literal: true

module DiscourseMcp
  module Tools
    module SiteSettingSupport
      module_function

      def project(setting)
        blocked = SiteSettingAdministration.blocked?(setting)
        {
          setting: setting[:setting].to_s,
          humanized_name: setting[:humanized_name].to_s.first(500),
          description: setting[:description].to_s.first(4_000),
          category: setting[:category],
          primary_area: setting[:primary_area],
          plugin: setting[:plugin],
          type: setting[:type].to_s,
          value: blocked ? nil : setting[:value],
          default: blocked ? nil : setting[:default],
          secret: blocked,
          overridden: SiteSettingAdministration.overridden?(setting),
          valid_values: bounded_collection(setting[:valid_values]),
          min: setting[:min],
          max: setting[:max],
          mandatory_values: bounded_collection(setting[:mandatory_values]),
          requires_confirmation: setting[:requires_confirmation].present?,
          depends_on: Array(setting[:depends_on]).first(50).map(&:to_s),
          depends_behavior: setting[:depends_behavior]&.to_s,
          depends_on_values: bounded_hash(setting[:depends_on_values]),
          themeable: setting[:themeable] == true,
          editable_by_this_tool: !blocked && !SiteSettingAdministration.unsupported_type?(setting),
        }
      end

      def bounded_collection(value)
        return [] if !value.is_a?(Array)

        value
          .first(200)
          .map do |item|
            if item.is_a?(Hash)
              item
                .slice(:id, :name, :value, "id", "name", "value")
                .transform_values { |entry| entry.to_s.first(1_000) }
            else
              item.to_s.first(1_000)
            end
          end
      end

      def bounded_hash(value)
        return {} if !value.is_a?(Hash)

        value
          .first(50)
          .to_h do |key, item|
            [key.to_s.first(200), Array(item).first(50).map { |entry| entry.to_s.first(1_000) }]
          end
      end
    end

    class ListSiteSettings
      REQUIRED_SCOPES = [Scopes::SITE_SETTINGS_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          categories:
            SchemaDefinition.array(
              items: SchemaDefinition.string(min_length: 1, max_length: 200),
              max_items: 50,
            ),
          plugin: SchemaDefinition.string(min_length: 1, max_length: 200),
          names:
            SchemaDefinition.array(
              items: SchemaDefinition.string(pattern: "^[a-z0-9_]+$", max_length: 200),
              max_items: 100,
            ),
          overridden_only: SchemaDefinition::BOOLEAN,
          offset: SchemaDefinition.integer(minimum: 0, default: 0),
          limit: SchemaDefinition.integer(minimum: 1, maximum: 500, default: 100),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          site_settings: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          meta: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        offset = arguments.fetch("offset", 0)
        limit = arguments.fetch("limit", 100)
        overridden_only = arguments.fetch("overridden_only", false)
        result =
          SiteSettingAdministration.list(
            guardian: request_context.guardian,
            categories: arguments["categories"],
            plugin: arguments["plugin"],
            names: arguments["names"],
            overridden_only:,
            offset:,
            limit:,
          )
        ToolHelpers.text_and_structured(
          site_settings: result.definitions.map { |setting| SiteSettingSupport.project(setting) },
          meta: {
            offset:,
            limit:,
            returned: result.definitions.length,
            total: result.total,
            overridden_only:,
            has_more: result.has_more,
            next_offset: (offset + result.definitions.length if result.has_more),
          },
        )
      end
    end

    class UpdateSiteSetting
      REQUIRED_SCOPES = [Scopes::SITE_SETTINGS_WRITE].freeze
      SETTING_VALUE_SCHEMA = {
        oneOf: [
          SchemaDefinition.string(max_length: 20_000),
          { type: "number" },
          SchemaDefinition::BOOLEAN,
          SchemaDefinition.array(
            items: {
              oneOf: [SchemaDefinition.string(max_length: 2_000), { type: "number" }],
            },
            max_items: 200,
          ),
        ],
      }.freeze

      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[setting operation expected_current_value confirm_change],
          setting: SchemaDefinition.string(pattern: "^[a-z0-9_]+$", max_length: 200),
          operation: SchemaDefinition.string(enum: %w[set reset_to_default]),
          value: SETTING_VALUE_SCHEMA,
          expected_current_value: SETTING_VALUE_SCHEMA,
          confirm_change: {
            const: true,
          },
          confirm_required_setting: {
            const: true,
          },
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          updated: SchemaDefinition::BOOLEAN,
          setting: SchemaDefinition.string,
          operation: SchemaDefinition.string,
          before: SchemaDefinition::OBJECT,
          after: SchemaDefinition::OBJECT,
          verified: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        guardian.ensure_is_admin!
        if arguments["confirm_change"] != true
          raise ToolError, I18n.t("mcp.errors.site_setting_change_confirmation_required")
        end

        setting_name = arguments.fetch("setting")
        operation = arguments.fetch("operation")
        result =
          SiteSettingAdministration.change!(
            guardian:,
            setting_name:,
            operation:,
            expected_current_value: arguments.fetch("expected_current_value"),
            confirm_required_setting: arguments.fetch("confirm_required_setting", false),
            **arguments.slice("value").symbolize_keys,
          )
        ToolHelpers.text_and_structured(
          updated: true,
          setting: setting_name,
          operation:,
          before: SiteSettingSupport.project(result.before),
          after: SiteSettingSupport.project(result.after),
          verified: true,
        )
      rescue SiteSettingAdministration::Failure => error
        raise ToolError,
              error.code ? I18n.t("mcp.errors.#{error.code}", **error.details) : error.message
      end
    end
  end
end
