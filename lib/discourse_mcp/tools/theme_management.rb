# frozen_string_literal: true

module DiscourseMcp
  module Tools
    module ThemeManagementSupport
      MAX_ENCODED_BYTES = ((ThemeAdministration::MAX_FILE_BYTES + 2) / 3) * 4

      ID_SCHEMA = SchemaDefinition.integer(minimum: 1).freeze
      NAME_SCHEMA = SchemaDefinition.string(min_length: 1, max_length: 255).freeze
      FILENAME_SCHEMA = NAME_SCHEMA.merge(not: { pattern: '[/\\\\\u0000\r\n]' }).freeze
      ENCODED_FILE_SCHEMA =
        SchemaDefinition.string(min_length: 1, max_length: MAX_ENCODED_BYTES).freeze

      module_function

      def summary(theme)
        {
          id: theme.id,
          name: theme.name,
          component: theme.component,
          enabled: theme.enabled,
          default: theme.default?,
          remote_theme_id: theme.remote_theme_id,
        }
      end
    end

    class ListThemes
      REQUIRED_SCOPES = [Scopes::THEMES_READ].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: [],
          limit: SchemaDefinition.integer(minimum: 1, maximum: 100),
          offset: SchemaDefinition.integer(minimum: 0),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          themes: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
          has_more: SchemaDefinition::BOOLEAN,
          next_offset: SchemaDefinition.integer(nullable: true),
        )

      def self.call(arguments:, request_context:)
        offset = arguments.fetch("offset", 0)
        limit = arguments.fetch("limit", 30)
        page = ThemeAdministration.list(guardian: request_context.guardian, offset:, limit:)
        ToolHelpers.text_and_structured(
          themes: page.themes.map { |theme| ThemeManagementSupport.summary(theme) },
          has_more: page.has_more,
          next_offset: (offset + limit if page.has_more),
        )
      rescue ThemeAdministration::Failure => error
        raise ToolError, ThemeSupport.error_message(error)
      end
    end

    class DeleteTheme
      REQUIRED_SCOPES = [Scopes::THEMES_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          theme_id: ThemeManagementSupport::ID_SCHEMA,
          expected_name: ThemeManagementSupport::NAME_SCHEMA,
          confirm: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          theme_id: SchemaDefinition.integer,
          deleted: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        theme =
          ThemeAdministration.destroy!(
            guardian: request_context.guardian,
            theme_id: arguments.fetch("theme_id"),
            expected_name: arguments.fetch("expected_name"),
            confirmed: arguments["confirm"],
          )
        ToolHelpers.text_and_structured(theme_id: theme.id, deleted: true)
      rescue ThemeAdministration::Failure => error
        raise ToolError, ThemeSupport.error_message(error)
      end
    end

    class InstallTheme
      REQUIRED_SCOPES = [Scopes::THEMES_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[confirm_external_code],
          remote_url: SchemaDefinition.string(min_length: 1, max_length: 10_000),
          branch: ThemeManagementSupport::NAME_SCHEMA,
          archive_data: ThemeManagementSupport::ENCODED_FILE_SCHEMA,
          filename: ThemeManagementSupport::FILENAME_SCHEMA,
          replace_theme_id: ThemeManagementSupport::ID_SCHEMA,
          expected_name: ThemeManagementSupport::NAME_SCHEMA,
          confirm_replace: SchemaDefinition::BOOLEAN,
          confirm_external_code: SchemaDefinition::BOOLEAN,
          run_migrations: SchemaDefinition::BOOLEAN,
          confirm_run_migrations: SchemaDefinition::BOOLEAN,
          components: SchemaDefinition.string(enum: %w[none merge sync]),
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          theme: SchemaDefinition::OBJECT,
          skipped_components: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
        )

      def self.call(arguments:, request_context:)
        theme =
          ThemeAdministration.install!(
            guardian: request_context.guardian,
            source_options: arguments,
          )
        ToolHelpers.text_and_structured(
          theme: ThemeManagementSupport.summary(theme),
          skipped_components: theme.skipped_child_components || [],
        )
      rescue ThemeAdministration::Failure => error
        raise ToolError, ThemeSupport.error_message(error)
      end
    end

    class SyncRemoteTheme
      REQUIRED_SCOPES = [Scopes::THEMES_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[theme_id action],
          theme_id: ThemeManagementSupport::ID_SCHEMA,
          action: SchemaDefinition.string(enum: %w[check update]),
          expected_remote_url: SchemaDefinition.string(min_length: 1, max_length: 10_000),
          confirm_external_code: SchemaDefinition::BOOLEAN,
          confirm_run_migrations: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          theme: SchemaDefinition::OBJECT,
          local_version: SchemaDefinition.string(nullable: true),
          remote_version: SchemaDefinition.string(nullable: true),
          skipped_components: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
        )

      def self.call(arguments:, request_context:)
        result =
          ThemeAdministration.synchronize_remote!(
            guardian: request_context.guardian,
            theme_id: arguments.fetch("theme_id"),
            options: arguments.except("theme_id"),
          )
        ToolHelpers.text_and_structured(
          theme: ThemeManagementSupport.summary(result.theme),
          local_version: result.remote.local_version,
          remote_version: result.remote.remote_version,
          skipped_components: result.remote.skipped_child_components,
        )
      rescue ThemeAdministration::Failure => error
        raise ToolError, ThemeSupport.error_message(error)
      end
    end

    class UploadThemeAsset
      REQUIRED_SCOPES = [Scopes::THEMES_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          filename: ThemeManagementSupport::FILENAME_SCHEMA,
          file_data: ThemeManagementSupport::ENCODED_FILE_SCHEMA,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          upload_id: SchemaDefinition.integer,
          attached: SchemaDefinition::BOOLEAN,
        )

      def self.call(arguments:, request_context:)
        upload =
          ThemeAdministration.upload_asset!(
            guardian: request_context.guardian,
            filename: arguments.fetch("filename"),
            file_data: arguments.fetch("file_data"),
          )
        ToolHelpers.text_and_structured(upload_id: upload.id, attached: false)
      rescue ThemeAdministration::Failure => error
        raise ToolError, ThemeSupport.error_message(error)
      end
    end

    class UpdateThemeSetting
      REQUIRED_SCOPES = [Scopes::THEMES_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          required: %w[theme_id name operation],
          theme_id: SchemaDefinition.integer,
          name: ThemeManagementSupport::NAME_SCHEMA,
          operation: SchemaDefinition.string(enum: %w[set revert]),
          value: {
            anyOf: [
              SchemaDefinition.string(max_length: 500_000),
              { type: "number" },
              SchemaDefinition::BOOLEAN,
              SchemaDefinition.array(items: { type: "object", maxProperties: 100 }, max_items: 100),
            ],
          },
          confirm: SchemaDefinition::BOOLEAN,
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(name: SchemaDefinition.string, value: SchemaDefinition::ANY)

      def self.call(arguments:, request_context:)
        name = arguments.fetch("name")
        value =
          ThemeAdministration.update_setting!(
            guardian: request_context.guardian,
            theme_id: arguments.fetch("theme_id"),
            name:,
            options: arguments.except("theme_id", "name"),
          )
        ToolHelpers.text_and_structured(name:, value:)
      rescue ThemeAdministration::Failure => error
        raise ToolError, ThemeSupport.error_message(error)
      end
    end

    class UpdateThemeTranslations
      REQUIRED_SCOPES = [Scopes::THEMES_WRITE].freeze
      INPUT_SCHEMA =
        SchemaDefinition.object(
          theme_id: SchemaDefinition.integer,
          expected_name: ThemeManagementSupport::NAME_SCHEMA,
          locale: SchemaDefinition.string(min_length: 1, max_length: 20),
          translations: {
            type: "object",
            minProperties: 1,
            maxProperties: 100,
            propertyNames: {
              maxLength: 255,
            },
            additionalProperties: SchemaDefinition.string(max_length: 10_000),
          },
        )
      OUTPUT_SCHEMA =
        SchemaDefinition.object(
          locale: SchemaDefinition.string,
          translations: SchemaDefinition.array(items: SchemaDefinition::OBJECT),
        )

      def self.call(arguments:, request_context:)
        locale = arguments.fetch("locale")
        theme =
          ThemeAdministration.update_translations!(
            guardian: request_context.guardian,
            theme_id: arguments.fetch("theme_id"),
            expected_name: arguments.fetch("expected_name"),
            locale:,
            changes: arguments.fetch("translations"),
          )
        I18n.with_locale(locale) do
          ToolHelpers.text_and_structured(
            locale:,
            translations:
              theme.reload.translations.map do |entry|
                { key: entry.key, value: entry.value, default: entry.default }
              end,
          )
        end
      rescue ThemeAdministration::Failure => error
        if error.code.in?(%i[theme_not_found theme_name_mismatch])
          I18n.with_locale(locale) { raise ToolError, ThemeSupport.error_message(error) }
        end
        raise ToolError, ThemeSupport.error_message(error)
      end
    end
  end
end
