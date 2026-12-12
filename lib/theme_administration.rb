# frozen_string_literal: true

require "base64"
require "tempfile"
require "uri"

module ThemeAdministration
  MAX_FILE_BYTES = 20 * 1024 * 1024
  JAVASCRIPT_NAME = "discourse/api-initializers/mcp-theme-code.js"
  Page = Data.define(:themes, :has_more)
  RemoteStatus = Data.define(:theme, :remote)

  class Failure < StandardError
    attr_reader :code, :details

    def initialize(code = nil, message: nil, **details)
      @code = code
      @details = code && message ? details.merge(message:) : details
      super(message)
    end
  end

  module_function

  def get!(guardian, id, preload: true)
    guardian.ensure_is_admin!
    scope = preload ? ::Theme.include_relations : ::Theme
    scope.find_by(id:) || raise(Failure.new(:theme_not_found))
  end

  def list(guardian:, offset: 0, limit: 30)
    guardian.ensure_is_admin!
    offset = Discourse::Utils.exact_integer(offset)
    unless offset&.between?(0, 9_223_372_036_854_775_807)
      raise Discourse::InvalidParameters.new(:offset)
    end

    themes = ::Theme.order(:name, :id).limit(limit + 1).offset(offset).to_a
    Page.new(themes: themes.first(limit), has_more: themes.size > limit)
  end

  def create!(guardian:, attributes:)
    guardian.ensure_can_create_theme!

    result =
      Themes::Create.call(
        guardian:,
        params: {
          name: attributes.fetch("name"),
          user_id: guardian.user.id,
          user_selectable: attributes.fetch("user_selectable", false),
          color_scheme_id: attributes["color_scheme_id"],
          component: attributes.fetch("component", false),
          default: attributes.fetch("default", false),
          theme_fields: normalize_fields(attributes["theme_fields"]),
        },
      )

    raise_create_failure!(result) if result.failure?

    record_site_customization(result.theme, guardian.user)
    result.theme
  end

  def update!(guardian:, theme_id:, attributes:)
    theme = find!(guardian, theme_id)
    child_theme_ids = attributes["child_theme_ids"]
    parent_theme_ids = attributes["parent_theme_ids"]
    if attributes.key?("component") && attributes["component"] != theme.component?
      if attributes["component"]
        child_theme_ids = []
      else
        parent_theme_ids = []
      end
    end
    if !guardian.can_edit_theme_relations?(
         theme,
         child_theme_ids: child_theme_ids,
         parent_theme_ids: parent_theme_ids,
       )
      raise Discourse::InvalidAccess
    end

    ensure_system_theme_editable!(theme, attributes)
    raise Failure.new(:theme_update_required) if attributes.empty?

    if attributes["default"] && attributes.fetch("component", theme.component?)
      raise Failure.new("themes.errors.component_no_default")
    end

    original_json = ThemeSerializer.new(theme, root: false).to_json
    ::Theme.transaction do
      if attributes.key?("component") && attributes["component"] != theme.component?
        raise Failure.new("themes.errors.component_no_default") if theme.default?
        if attributes["component"]
          theme.switch_to_component!
        else
          theme.switch_to_theme!
        end
        theme.reload
        guardian.ensure_can_edit_theme!(theme)
      end
      assign_changes(theme, attributes)
      if !theme.save
        message = theme.errors.full_messages.join(", ").presence
        raise Failure.new(message ? nil : :theme_update_failed, message:)
      end

      apply_default(theme, attributes)
      theme = ::Theme.include_relations.find(theme.id)
      logger = StaffActionLogger.new(guardian.user)
      logger.log_theme_change(original_json, theme)
      if theme.component? && attributes.key?("enabled")
        if theme.enabled?
          logger.log_theme_component_enabled(theme)
        else
          logger.log_theme_component_disabled(theme)
        end
      end
      record_site_customization(theme, guardian.user)
    end

    theme
  rescue Discourse::InvalidParameters,
         ::Theme::InvalidFieldTargetError,
         ::Theme::InvalidFieldTypeError => error
    raise Failure.new(
            error.message.present? ? nil : :theme_update_failed,
            message: error.message.presence,
          )
  end

  def set_code!(guardian:, theme_id:, expected_code_revision:, code:)
    theme = find!(guardian, theme_id)
    ensure_fields_editable!(theme)
    provided = %w[css javascript].select { |key| code.key?(key) }
    raise Failure.new(:theme_code_required) if provided.empty?
    provided.each do |key|
      unless code[key].is_a?(String) && code[key].length <= 65_536
        raise Failure.new(:theme_code_too_large)
      end
    end

    Theme.transaction do
      theme.lock!
      unless expected_code_revision == code_revision(theme) ||
               expected_code_revision == legacy_code_revision(theme)
        raise Failure.new(:theme_code_stale)
      end
      fields = []
      if provided.include?("css")
        fields << { "target" => "common", "name" => "scss", "value" => code["css"] }
      end
      if provided.include?("javascript")
        fields << {
          "target" => "extra_js",
          "name" => JAVASCRIPT_NAME,
          "value" => code["javascript"],
        }
      end
      theme = update!(guardian:, theme_id: theme.id, attributes: { "theme_fields" => fields })
      theme.reload
      if provided.include?("css") && code["css"].present?
        theme.theme_fields.find_by!(target_id: Theme.targets[:common], name: "scss").compile_scss
      end
      if provided.include?("javascript") && (javascript = theme.load_all_extra_js).present?
        compiler = ThemeJavascriptCompiler.new(theme.id, theme.name, minify: false)
        compiler.append_tree(javascript)
        if error = compiler.error
          raise Failure.new(:theme_code_js_invalid, message: error.message)
        end
      end
      theme
    end
  rescue ActiveRecord::RecordNotFound
    raise Failure.new(:theme_not_found)
  rescue SassC::SyntaxError, SassC::NotRenderedError, AssetProcessor::TranspileError => error
    raise Failure.new(:theme_code_compile_failed, message: error.message)
  end

  def destroy!(guardian:, theme_id:, expected_name:, confirmed:)
    theme = find!(guardian, theme_id)
    confirm!(confirmed)
    theme.with_lock do
      check_name!(theme, expected_name)
      result = Themes::Destroy.call(guardian:, params: { id: theme.id })
      raise Discourse::InvalidAccess if result["result.policy.can_edit_theme"]&.failure?
      raise Failure.new(:theme_delete_failed) if result.failure? || ::Theme.exists?(theme.id)
    end
    theme
  rescue ActiveRecord::RecordNotFound
    raise Failure.new(:theme_delete_failed)
  end

  def inspect_archive!(encoded, filename)
    with_file(encoded) do |file|
      importer = ThemeStore::ZipImporter.new(file.path, filename)
      begin
        importer.import!
        names = []
        Dir.glob("**/*", base: importer.temp_folder, sort: false) do |name|
          next unless File.file?(File.join(importer.temp_folder, name))
          names << name.scrub.gsub(/[[:cntrl:]]/, "").truncate(120)
          break if names.size == 20
        end
        { sha256: Digest::SHA256.file(file.path).hexdigest, files: names }
      ensure
        importer.cleanup!
      end
    end
  rescue RemoteTheme::ImportError => error
    raise Failure.new(message: error.message)
  end

  def install!(guardian:, source_options:, expected_archive_sha256: nil)
    guardian.ensure_can_create_theme!
    confirm!(source_options["confirm_external_code"])
    original_json = nil
    logger = StaffActionLogger.new(guardian.user)
    if install_source!(source_options) == "remote_url"
      if (
           source_options.keys &
             %w[filename replace_theme_id expected_name confirm_replace components]
         ).present?
        raise Failure.new(:theme_install_options_invalid)
      end
      if source_options["run_migrations"] == false
        raise Failure.new(:theme_repository_migrations_required)
      end
      confirm!(source_options["confirm_run_migrations"])
      remote = source_options.fetch("remote_url").strip
      guardian.ensure_allowed_theme_repo_import!(remote)
      theme =
        RemoteTheme.import_theme(remote, guardian.user, branch: source_options["branch"], guardian:)
    else
      raise Discourse::InvalidAccess if !::Theme.allowed_remote_theme_ids.nil?
      if source_options.key?("branch") ||
           (
             !source_options.key?("replace_theme_id") &&
               (source_options.keys & %w[expected_name confirm_replace]).present?
           )
        raise Failure.new(:theme_install_options_invalid)
      end
      filename = source_options.fetch("filename", "")
      unless filename.match?(/\.(zip|gz|tgz)\z/i)
        raise Failure.new("themes.import_error.unknown_file_type")
      end
      if source_options["replace_theme_id"]
        existing = find!(guardian, source_options["replace_theme_id"])
        raise Discourse::InvalidAccess if existing.system?
        confirm!(source_options["confirm_replace"])
        check_name!(existing, source_options["expected_name"])
        before_replace = ->(locked_theme) do
          raise Failure.new(:theme_not_found) unless locked_theme

          guardian.ensure_can_edit_theme!(locked_theme)
          raise Discourse::InvalidAccess if locked_theme.system?
          check_name!(locked_theme, source_options["expected_name"])
          original_json = logger.theme_json(locked_theme)
        end
      end
      run_migrations = source_options.fetch("run_migrations", false)
      components = source_options.fetch("components", "none")
      if components != "none" && !run_migrations
        raise Failure.new(:theme_component_migrations_required)
      end
      confirm!(source_options["confirm_run_migrations"]) if run_migrations
      theme =
        with_file(source_options.fetch("archive_data")) do |file|
          if expected_archive_sha256 &&
               Digest::SHA256.file(file.path).hexdigest != expected_archive_sha256
            raise Failure.new(:theme_archive_changed)
          end
          RemoteTheme.update_zipped_theme(
            file.path,
            filename,
            user: guardian.user,
            theme_id: source_options["replace_theme_id"],
            update_components: components,
            run_migrations:,
            skip_component_failures: true,
            guardian:,
            before_replace:,
          )
        end
    end
    logger.log_theme_change(original_json, theme)
    theme
  rescue RemoteTheme::ImportError, ::Theme::SettingsMigrationError => error
    raise Failure.new(message: error.message)
  end

  def install_source!(options)
    sources = %w[remote_url archive_data].select { |key| options.key?(key) }
    unless sources.one? && options[sources.first].present?
      raise Failure.new(:theme_install_source_required)
    end
    sources.first
  end

  def approved_remote_source!(guardian:, theme_id:)
    _, remote = remote_for_sync!(guardian, theme_id, public_repository_only: true)
    remote_source(remote)
  end

  def synchronize_remote!(
    guardian:,
    theme_id:,
    options:,
    public_repository_only: false,
    expected_source: nil
  )
    theme, remote = remote_for_sync!(guardian, theme_id, public_repository_only:)
    if expected_source && expected_source != remote_source(remote)
      raise Failure.new(:theme_source_changed)
    end
    if options.key?("expected_remote_url") && options["expected_remote_url"] != remote.remote_url
      raise Failure.new(:theme_remote_mismatch)
    end
    if options.fetch("action") == "update"
      confirm!(options["confirm_external_code"])
      confirm!(options["confirm_run_migrations"])
      original = ThemeSerializer.new(theme, root: false).to_json
      remote.update_from_remote(raise_on_import_error: true, guardian:)
      StaffActionLogger.new(guardian.user).log_theme_change(original, theme.reload)
    else
      remote.update_remote_version
    end
    raise Failure.new(message: remote.last_error_text) if remote.last_error_text.present?
    RemoteStatus.new(theme: theme.reload, remote:)
  rescue RemoteTheme::ImportError, ::Theme::SettingsMigrationError => error
    raise Failure.new(message: error.message)
  end

  def remote_for_sync!(guardian, theme_id, public_repository_only:)
    theme = find!(guardian, theme_id)
    remote = theme.remote_theme
    raise Failure.new(:theme_not_remote) unless remote&.is_git?
    if public_repository_only
      raise Discourse::InvalidAccess if remote.private_key.present?
      ensure_public_repository!(remote.remote_url)
    end
    guardian.ensure_allowed_theme_repo_import!(remote.remote_url)
    [theme, remote]
  end
  private_class_method :remote_for_sync!

  def remote_source(remote)
    { "remote_url" => remote.remote_url, "branch" => remote.branch, "remote_theme_id" => remote.id }
  end
  private_class_method :remote_source

  def ensure_public_repository!(url)
    uri = URI.parse(url.strip)
    unless uri.is_a?(URI::HTTPS) && uri.host.present? && uri.userinfo.blank? && uri.query.blank?
      raise Discourse::InvalidParameters
    end
  rescue URI::Error
    raise Discourse::InvalidParameters
  end

  def upload_asset!(guardian:, filename:, file_data:)
    guardian.ensure_is_admin!
    raise Discourse::InvalidAccess if !::Theme.allowed_remote_theme_ids.nil?
    maximum = [
      [SiteSetting.max_image_size_kb, SiteSetting.max_attachment_size_kb].max.kilobytes,
      MAX_FILE_BYTES,
    ].min
    upload =
      with_file(file_data, maximum:) do |file|
        UploadCreator.new(file, filename, for_theme: true).create_for(guardian.user.id)
      end
    raise Failure.new(message: upload.errors.full_messages.join(", ")) if upload.errors.present?
    upload
  end

  def update_setting!(guardian:, theme_id:, name:, options:)
    theme = find!(guardian, theme_id)
    setting = theme.settings[name.to_sym]
    raise Discourse::NotFound unless setting
    if options.fetch("operation") == "revert"
      confirm!(options["confirm"])
      raise Failure.new(:theme_setting_value_invalid) if options.key?("value")
      value = setting.default
    else
      if !options.key?("value") || options["value"].nil?
        raise Failure.new(:theme_setting_value_invalid)
      end
      value = options["value"]
      value = JSON.parse(value) if setting.type_name == :objects && value.is_a?(String)
      valid_type =
        case setting.type_name
        when :string
          value.is_a?(String)
        when :upload
          value.is_a?(String) || value.is_a?(Integer)
        else
          ThemeSettingsValidator.is_valid_value_type?(value, setting.type)
        end
      unless valid_type
        raise Failure.new(:theme_setting_type_invalid, name:, type: setting.type_name)
      end
    end
    ThemeSettingUpdater.update(guardian, theme, name, value)
    record_site_customization(theme, guardian.user)
    theme.reload.cached_settings[name.to_sym]
  rescue Discourse::NotFound
    raise Failure.new(:theme_setting_not_found)
  rescue Discourse::InvalidParameters => error
    raise Failure.new(message: error.message)
  rescue JSON::ParserError
    raise Failure.new(:theme_setting_value_invalid)
  end

  def update_translations!(guardian:, theme_id:, locale:, expected_name:, changes:)
    guardian.ensure_is_admin!
    if I18n.available_locales.exclude?(locale.to_sym)
      raise Failure.new("errors.messages.invalid_locale", invalid_locale: locale)
    end
    I18n.with_locale(locale) do
      theme = find!(guardian, theme_id)
      check_name!(theme, expected_name)
      original = ThemeSerializer.new(theme, root: false).to_json
      ::Theme.transaction do
        ThemeTranslationUpdater.assign(guardian, theme, changes)
        theme.save!
        StaffActionLogger.new(guardian.user).log_theme_change(original, theme)
      end
      theme
    end
  rescue Discourse::NotFound
    raise Failure.new(:theme_translation_not_found)
  end

  def ensure_system_theme_editable!(theme, attributes)
    return if !theme.system?

    requested = attributes.keys
    raise Discourse::InvalidAccess if (requested - ::Theme::EDITABLE_SYSTEM_ATTRIBUTES).present?
  end
  private_class_method :ensure_system_theme_editable!

  def assign_changes(theme, attributes)
    ASSIGNABLE_FIELDS.each do |field|
      theme.public_send("#{field}=", attributes[field]) if attributes.key?(field)
    end

    if attributes.key?("child_theme_ids")
      ids = attributes["child_theme_ids"]
      if ids.present? &&
           (theme.component? || Theme.where(id: ids, component: true).count != ids.uniq.length)
        raise Failure.new(:theme_children_must_be_components)
      end
      theme.child_theme_ids = ids
    end
    if attributes.key?("parent_theme_ids")
      ids = attributes["parent_theme_ids"]
      if ids.present? &&
           (!theme.component? || Theme.where(id: ids, component: false).count != ids.uniq.length)
        raise Failure.new(:theme_parents_must_be_themes)
      end
      theme.parent_theme_ids = ids
    end

    return if !attributes.key?("theme_fields")

    ensure_fields_editable!(theme)
    normalize_fields(attributes["theme_fields"]).each do |field|
      theme.set_field(
        target: field.fetch("target"),
        name: field.fetch("name"),
        value: field["value"],
        type: field["type"],
        type_id: field["type_id"],
        upload_id: field["upload_id"],
      )
    end
  end

  def apply_default(theme, attributes)
    return if !attributes.key?("default")

    if attributes["default"]
      theme.set_default!
    elsif theme.default?
      ::Theme.clear_default!
    end
  end

  ASSIGNABLE_FIELDS = %w[
    name
    color_scheme_id
    dark_color_scheme_id
    user_selectable
    enabled
    auto_update
  ].freeze

  def normalize_fields(fields)
    Array(fields).map do |field|
      normalized =
        field.slice("name", "target", "value", "type", "type_id", "upload_id").compact_blank
      normalized["value"] = field["value"] if field.key?("value")
      if normalized["type"].present? && !ThemeField.types.key?(normalized["type"].to_sym)
        raise Failure.new(:theme_field_type_invalid, type: normalized["type"])
      end
      if field.key?("value") && !field["value"].is_a?(String)
        raise Failure.new(:theme_field_value_required, name: normalized["name"])
      end
      type_id =
        normalized["type_id"] ||
          (ThemeField.types[normalized["type"].to_sym] if normalized["type"].present?) ||
          ThemeField.guess_type(name: normalized["name"], target: normalized["target"])
      upload_field = [
        ThemeField.types[:theme_upload_var],
        ThemeField.types[:theme_screenshot_upload_var],
      ].include?(type_id)

      if normalized["upload_id"].present?
        raise Failure.new(:theme_field_source_conflict) if normalized["value"].present?
        raise Failure.new(:theme_inline_field_upload, name: normalized["name"]) unless upload_field
        unless Upload.exists?(id: normalized["upload_id"], secure: false)
          raise Failure.new(:theme_field_upload_not_found)
        end
      elsif !normalized.key?("value")
        raise Failure.new(:theme_field_value_required, name: normalized["name"])
      end

      if normalized["value"].present? && type_id && Theme.targets[normalized["target"]&.to_sym]
        candidate =
          ThemeField.new(
            name: normalized["name"],
            target_id: Theme.targets[normalized["target"].to_sym],
            type_id: type_id,
          )
        if [
             ThemeField.types[:html],
             ThemeField.types[:scss],
             ThemeField.types[:js],
             ThemeField.types[:yaml],
             ThemeField.types[:json],
           ].include?(type_id) && candidate.file_path.nil?
          raise Failure.new(:theme_field_location_invalid)
        end
      end

      normalized
    end
  end

  def applies_to_default_theme?(theme)
    if theme.component?
      theme.enabled? && theme.parent_theme_ids.include?(SiteSetting.default_theme_id)
    else
      theme.default?
    end
  end

  # Ticks the admin's "Customize your site" onboarding step, but only for a
  # change visitors see.
  def record_site_customization(theme, user)
    return if !applies_to_default_theme?(theme)

    AdminOnboarding.complete_step("select_theme", user)
  end

  def code_revision(theme)
    DB.query_single(<<~SQL, theme_id: theme.id).sole
      SELECT encode(sha256(convert_to(COALESCE(json_agg(
        json_build_array(
          target_id, name, type_id, encode(sha256(convert_to(value, 'UTF8')), 'hex'), upload_id
        ) ORDER BY id
      )::text, '[]'), 'UTF8')), 'hex')
      FROM theme_fields
      WHERE theme_id = :theme_id
    SQL
  end

  # Old approvals may still have the revision calculated over the full field bodies.
  def legacy_code_revision(theme)
    Digest::SHA256.hexdigest(
      theme
        .theme_fields
        .reorder(:id)
        .pluck(:target_id, :name, :type_id, :value, :upload_id)
        .to_json,
    )
  end

  private_class_method :legacy_code_revision

  def raise_create_failure!(result)
    if result["result.policy.ensure_remote_themes_are_not_allowlisted"]&.failure?
      raise Discourse::InvalidAccess
    end

    contract = result["result.contract.default"]
    raise Failure.new(message: contract.errors.full_messages.to_sentence) if contract&.failure?

    model_failure = result["result.model.theme"]
    raise Failure.new(message: model_failure.exception.message) if model_failure&.exception

    theme = result[:theme]
    raise Failure.new(message: theme.errors.full_messages.join(", ")) if theme&.errors.present?

    raise Failure.new(:theme_create_failed)
  end

  def ensure_fields_editable!(theme)
    raise Discourse::InvalidAccess if !::Theme.allowed_remote_theme_ids.nil?
    raise Discourse::InvalidAccess if theme.remote_theme&.is_git?
  end

  def find!(guardian, id)
    guardian.ensure_is_admin!
    theme = ::Theme.include_relations.find_by(id:) || raise(Failure.new(:theme_not_found))
    guardian.ensure_can_edit_theme!(theme)
    theme
  end

  def confirm!(value)
    raise Failure.new(:theme_confirmation_required) unless value == true
  end

  def check_name!(theme, name)
    raise Failure.new(:theme_name_mismatch) unless theme.name == name
  end

  def with_file(encoded, maximum: MAX_FILE_BYTES)
    raise Failure.new(:upload_too_large) if encoded.bytesize > ((maximum + 2) / 3) * 4
    begin
      data = Base64.strict_decode64(encoded)
    rescue ArgumentError
      raise Failure.new(:invalid_upload_data)
    end
    raise Failure.new(:upload_too_large) if data.bytesize > maximum
    Tempfile.create("mcp-theme", binmode: true) do |file|
      file.write(data)
      file.rewind
      yield file
    end
  end
end
