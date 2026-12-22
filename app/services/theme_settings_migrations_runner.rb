# frozen_string_literal: true

class ThemeSettingsMigrationsRunner
  # Methods defined in this module will be made available in the JS context where the theme settings migrations are
  # executed.
  #
  # Defining a method `get_category_id_by_name` will result in the `getCategoryIdByName` function being made available
  # in the JS context that migrations are ran in.
  module Helpers
    extend self

    # @param [String] Name of the category to retrieve the id of.
    # @return [Integer|nil] The id of the category with the given name or nil if a category does not exist for the given
    #   name.
    def get_category_id_by_name(category_name)
      Category.where("name_lower = LOWER(?)", category_name).pick(:id)
    end

    # @param [String] Slug of the category to retrieve the id of.
    # @return [Integer|nil] The id of the category with the given slug or nil if a category does not exist for the given
    #   slug.
    def get_category_id_by_slug(category_slug)
      Category.where(slug: category_slug).pick(:id)
    end

    # @param [String] URL string to check if it is a valid absolute URL, path or anchor.
    # @return [Boolean] True if the URL is a valid URL or path, false otherwise.
    def is_valid_url(url)
      UrlHelper.is_valid_url?(url)
    end
  end

  Migration = Struct.new(:version, :name, :original_name, :code, :theme_field_id)

  HELPER_MAX_CALLS = 100

  MIGRATION_MODULE = "migration.js"
  HELPERS_MODULE = "discourse/theme/migration-helpers"

  MIGRATION_ENTRY_POINT_JS = <<~JS
    async function main(settingsObj) {
      const migrate = (await import("#{MIGRATION_MODULE}")).default;
      const helpers = __helpers;

      if (!migrate) {
        throw new Error("no_exported_migration_function");
      }

      if (typeof migrate !== "function") {
        throw new Error("default_export_is_not_a_function");
      }

      const map = new Map(Object.entries(settingsObj));
      const translations = [];
      const translationKeys = new Set();
      const migratedSettings = new Set();
      helpers.migrateSettingToTranslation = (settingName, translationKey) => {
        if (typeof translationKey !== "string") {
          throw new Error("The translation key must be a string");
        }
        translationKeys.add(translationKey);

        if (!map.has(settingName)) {
          return;
        }

        const value = map.get(settingName);
        if (typeof value !== "string") {
          throw new Error("The setting value must be a string");
        }

        migratedSettings.add(settingName);
        translations.push({ key: translationKey, value });
        map.delete(settingName);
      };
      const updatedMap = migrate(map, helpers);

      if (!updatedMap) {
        throw new Error("migration_function_no_returned_value");
      }

      if (!(updatedMap instanceof Map)) {
        throw new Error("migration_function_wrong_return_type");
      }

      for (const settingName of migratedSettings) {
        updatedMap.delete(settingName);
      }

      return { settings: Object.fromEntries(updatedMap.entries()), translations, translationKeys: [...translationKeys] };
    }
  JS

  private_constant :MIGRATION_MODULE, :HELPERS_MODULE, :MIGRATION_ENTRY_POINT_JS

  def initialize(theme, limit: 100, fuel: 12_500_000_000, memory: 4.megabytes)
    @theme = theme
    @limit = limit
    @fuel = fuel
    @memory = memory
  end

  def run(fields: nil, raise_error_on_out_of_sequence: true)
    fields ||= lookup_pending_migrations_fields

    count = fields.count
    return [] if count == 0

    raise_error("themes.import_error.migrations.too_many_pending_migrations") if count > @limit

    migrations = convert_fields_to_migrations(fields)
    migrations.sort_by!(&:version)

    current_migration_version =
      @theme.theme_settings_migrations.order(version: :desc).pick(:version)

    current_migration_version ||= -Float::INFINITY

    current_settings = lookup_overriden_settings

    migrations.map do |migration|
      if migration.version <= current_migration_version && raise_error_on_out_of_sequence
        raise_error(
          "themes.import_error.migrations.out_of_sequence",
          name: migration.original_name,
          current: current_migration_version,
        )
      end

      output = execute(migration, current_settings)
      translations = output.fetch("translations")
      validate_translation_keys(output.fetch("translationKeys"), migration)
      migrated_settings = output.fetch("settings")

      results = {
        version: migration.version,
        name: migration.name,
        original_name: migration.original_name,
        theme_field_id: migration.theme_field_id,
        settings_before: current_settings,
        settings_after: migrated_settings,
        translations: translations,
      }
      current_settings = migrated_settings
      current_migration_version = migration.version
      results
    rescue QuickRacer::ParseError => error
      raise_error(
        "themes.import_error.migrations.syntax_error",
        name: migration.original_name,
        error: error.js_message || error.message,
      )
    rescue QuickRacer::OutOfMemoryError
      raise_error(
        "themes.import_error.migrations.exceeded_memory_limit",
        name: migration.original_name,
      )
    rescue QuickRacer::ScriptTerminatedError
      raise_error("themes.import_error.migrations.out_of_fuel", name: migration.original_name)
    rescue QuickRacer::RuntimeError => error
      message = error.js_message || error.message
      if message.include?("no_exported_migration_function")
        raise_error(
          "themes.import_error.migrations.no_exported_function",
          name: migration.original_name,
        )
      elsif message.include?("default_export_is_not_a_function")
        raise_error(
          "themes.import_error.migrations.default_export_not_a_function",
          name: migration.original_name,
        )
      elsif message.include?("migration_function_no_returned_value")
        raise_error(
          "themes.import_error.migrations.no_returned_value",
          name: migration.original_name,
        )
      elsif message.include?("migration_function_wrong_return_type")
        raise_error(
          "themes.import_error.migrations.wrong_return_type",
          name: migration.original_name,
        )
      else
        raise_error(
          "themes.import_error.migrations.runtime_error",
          name: migration.original_name,
          error: message,
        )
      end
    rescue QuickRacer::ScriptError => error
      raise_error(
        "themes.import_error.migrations.runtime_error",
        name: migration.original_name,
        error: error.message,
      )
    end
  end

  private

  def lookup_pending_migrations_fields
    @theme
      .migration_fields
      .left_joins(:theme_settings_migration)
      .where(theme_settings_migration: { id: nil })
      .order(created_at: :asc)
  end

  def convert_fields_to_migrations(fields)
    fields.map do |field|
      match_data = /\A(?<version>\d{4})-(?<name>.+)/.match(field.name)

      if !match_data
        raise_error("themes.import_error.migrations.invalid_filename", filename: field.name)
      end

      version = match_data[:version].to_i
      name = match_data[:name]
      original_name = field.name

      Migration.new(
        version: version,
        name: name,
        original_name: original_name,
        code: field.value,
        theme_field_id: field.id,
      )
    end
  end

  def validate_translation_keys(keys, migration)
    return if keys.empty?

    field = @theme.theme_fields.find_by(target_id: Theme.targets[:translations], name: "en")
    data = field&.raw_translation_data&.fetch(:en, {}) || {}
    declared_keys =
      ThemeTranslationManager
        .list_from_hash(locale: "en", hash: data, theme: @theme)
        .map(&:key)
        .to_set

    keys.each do |key|
      if !declared_keys.include?(key)
        raise_error(
          "themes.import_error.migrations.invalid_translation_key",
          name: migration.original_name,
          key: key,
        )
      end
    end
  rescue ThemeTranslationParser::InvalidYaml => error
    raise_error(
      "themes.import_error.migrations.runtime_error",
      name: migration.original_name,
      error: error.message,
    )
  end

  def lookup_overriden_settings
    hash = {}
    @theme.theme_settings.each { |row| hash[row.name] = ThemeSettingsManager.cast_row_value(row) }
    hash
  end

  def execute(migration, settings)
    context = QuickRacer::Context.new(fuel: @fuel, max_memory: @memory)

    context.eval(<<~JS)
      globalThis.console = { debug() {}, error() {}, info() {}, log() {}, warn() {} };
    JS
    context.add_module(MIGRATION_MODULE, migration.code)
    context.add_module(HELPERS_MODULE, "export default __helpers;")

    Helpers.instance_methods.each do |method_name|
      context.attach(
        "__helpers.#{method_name.to_s.camelize(:lower)}",
        Helpers.method(method_name),
        max_calls: HELPER_MAX_CALLS,
      )
    end

    context.eval(MIGRATION_ENTRY_POINT_JS, filename: "migration-entrypoint.js")

    context.call("main", settings)
  ensure
    context&.dispose
  end

  def raise_error(message_key, **i18n_args)
    raise Theme::SettingsMigrationError.new(I18n.t(message_key, **i18n_args))
  end
end
