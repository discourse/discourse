# frozen_string_literal: true

require "theme_administration"

module DiscourseMcp
  module Tools
    module ThemeSupport
      # Mirrors Theme.targets / ThemeField.types; inlined so registration does not
      # depend on app autoloading during boot.
      TARGETS = %w[
        common
        desktop
        mobile
        settings
        translations
        extra_scss
        extra_js
        tests_js
        migrations
        about
      ].freeze
      FIELD_TYPES = %w[
        html
        scss
        theme_upload_var
        theme_color_var
        theme_var
        yaml
        js
        theme_screenshot_upload_var
        json
      ].freeze

      FIELD_INPUT_SCHEMA = {
        type: "object",
        properties: {
          name: SchemaDefinition.string(min_length: 1, max_length: 255),
          target: SchemaDefinition.string(enum: TARGETS),
          value:
            SchemaDefinition.string(
              max_length: 1_000_000,
              description:
                "Inline source code or text for this field. Put CSS, SCSS, JavaScript, HTML, and YAML source here. An empty string removes an existing inline field.",
            ),
          type: SchemaDefinition.string(enum: FIELD_TYPES),
          type_id:
            SchemaDefinition.integer(
              minimum: 0,
              description:
                "Advanced numeric field type. Prefer type or allow inference from name and target.",
            ),
          upload_id:
            SchemaDefinition.integer(
              minimum: 1,
              description:
                "An existing upload ID returned by an upload tool. Only valid with type theme_upload_var or theme_screenshot_upload_var. Omit value when supplying upload_id. For inline source code, use value and omit upload_id.",
            ),
        },
        required: %w[name target],
        additionalProperties: false,
      }.freeze

      module_function

      def theme_json(theme)
        {
          id: theme.id,
          name: theme.name,
          component: theme.component,
          enabled: theme.enabled,
          activation: {
            applies_to_default_theme: ThemeAdministration.applies_to_default_theme?(theme),
            note:
              "Enabled does not mean applied. Components must be attached to a theme; standalone themes must be default or selected by a user. Browser appearance is not verified.",
          },
          user_selectable: theme.user_selectable,
          color_scheme_id: theme.color_scheme_id,
          dark_color_scheme_id: theme.dark_color_scheme_id,
          default: theme.default?,
          remote_theme_id: theme.remote_theme_id,
          child_theme_ids: theme.child_theme_ids,
          parent_theme_ids: theme.parent_theme_ids,
          created_at: theme.created_at.iso8601,
          updated_at: theme.updated_at.iso8601,
          theme_fields: theme.theme_fields.map { |field| theme_field_json(field) },
          code_revision: ThemeAdministration.code_revision(theme),
          settings:
            theme.settings.values.map do |setting|
              ThemeSettingsSerializer.new(setting, root: false).as_json
            end,
          translations:
            theme.translations.map do |translation|
              { key: translation.key, value: translation.value, default: translation.default }
            end,
        }
      end

      def theme_field_json(field)
        {
          name: field.name,
          target: ::Theme.lookup_target(field.target_id)&.to_s,
          type_id: field.type_id,
          value: field.value,
          upload_id: field.upload_id,
          error: field.error.presence,
          file_path: field.file_path,
        }
      end

      def code_revision(theme)
        ThemeAdministration.code_revision(theme)
      end

      def error_message(error)
        return error.message if error.code.nil?

        key = error.code.is_a?(String) ? error.code : "mcp.errors.#{error.code}"
        I18n.t(key, **error.details)
      end
    end

    class SetThemeCode
      JAVASCRIPT_NAME = ThemeAdministration::JAVASCRIPT_NAME
      REQUIRED_SCOPES = [Scopes::THEMES_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[theme_id expected_code_revision],
          theme_id: SchemaDefinition.integer,
          expected_code_revision: SchemaDefinition.string(pattern: "^[0-9a-f]{64}$"),
          css: SchemaDefinition.string(max_length: 65_536),
          javascript: SchemaDefinition.string(max_length: 65_536),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          theme: SchemaDefinition::OBJECT,
          verification: SchemaDefinition::OBJECT,
        )

      def self.call(arguments:, request_context:)
        guardian = request_context.guardian
        guardian.ensure_is_admin!
        theme =
          ThemeAdministration.set_code!(
            guardian:,
            theme_id: arguments.fetch("theme_id"),
            expected_code_revision: arguments.fetch("expected_code_revision"),
            code: arguments.slice("css", "javascript"),
          )
        ToolHelpers.text_and_structured(
          theme: ThemeSupport.theme_json(theme),
          verification: {
            saved: true,
            compilation_checked: true,
            browser_verified: false,
            note:
              "Saved and compilation checked; this does not verify selectors, imports in other files, or rendered browser behavior.",
          },
        )
      rescue ThemeAdministration::Failure => error
        raise ToolError, ThemeSupport.error_message(error)
      end
    end

    class GetTheme
      REQUIRED_SCOPES = [Scopes::THEMES_READ].freeze
      INPUT_SCHEMA = SchemaDefinition.object(theme_id: SchemaDefinition.integer)
      OUTPUT_SCHEMA = SchemaDefinition.object(theme: SchemaDefinition::OBJECT)

      def self.call(arguments:, request_context:)
        theme = ThemeAdministration.get!(request_context.guardian, arguments.fetch("theme_id"))
        ToolHelpers.text_and_structured(theme: ThemeSupport.theme_json(theme))
      rescue ThemeAdministration::Failure => error
        raise ToolError, ThemeSupport.error_message(error)
      end
    end

    class CreateTheme
      REQUIRED_SCOPES = [Scopes::THEMES_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[name],
          name: SchemaDefinition.string(min_length: 1, max_length: 100),
          user_selectable: {
            type: "boolean",
            default: false,
          },
          color_scheme_id: SchemaDefinition.integer(minimum: 1),
          component: {
            type: "boolean",
            default: false,
          },
          default: {
            type: "boolean",
            default: false,
          },
          theme_fields:
            SchemaDefinition.array(items: ThemeSupport::FIELD_INPUT_SCHEMA, max_items: 100),
        )
      OUTPUT_SCHEMA = SchemaDefinition.object(theme: SchemaDefinition::OBJECT)

      def self.call(arguments:, request_context:)
        theme =
          ThemeAdministration.create!(guardian: request_context.guardian, attributes: arguments)
        ToolHelpers.text_and_structured(theme: ThemeSupport.theme_json(theme))
      rescue ThemeAdministration::Failure => error
        raise ToolError, ThemeSupport.error_message(error)
      end
    end

    class UpdateTheme
      REQUIRED_SCOPES = [Scopes::THEMES_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[theme_id],
          theme_id: SchemaDefinition.integer,
          name: SchemaDefinition.string(min_length: 1, max_length: 100),
          color_scheme_id: SchemaDefinition.integer(minimum: 1),
          dark_color_scheme_id: SchemaDefinition.integer(minimum: 1),
          user_selectable: SchemaDefinition::BOOLEAN,
          component: {
            type: "boolean",
            description:
              "Convert in place between theme and component. The default theme cannot be converted.",
          },
          enabled: SchemaDefinition::BOOLEAN,
          auto_update: SchemaDefinition::BOOLEAN,
          default: SchemaDefinition::BOOLEAN,
          theme_fields:
            SchemaDefinition.array(items: ThemeSupport::FIELD_INPUT_SCHEMA, max_items: 100),
          child_theme_ids:
            SchemaDefinition.array(items: SchemaDefinition.integer(minimum: 1), max_items: 50),
          parent_theme_ids: SchemaDefinition.array(items: SchemaDefinition.integer, max_items: 50),
        )
      OUTPUT_SCHEMA = SchemaDefinition.object(theme: SchemaDefinition::OBJECT)

      def self.call(arguments:, request_context:)
        theme =
          ThemeAdministration.update!(
            guardian: request_context.guardian,
            theme_id: arguments.fetch("theme_id"),
            attributes: arguments.except("theme_id"),
          )
        ToolHelpers.text_and_structured(theme: ThemeSupport.theme_json(theme))
      rescue ThemeAdministration::Failure => error
        raise ToolError, ThemeSupport.error_message(error)
      end
    end
  end
end
