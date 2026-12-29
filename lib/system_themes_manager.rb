# frozen_string_literal: true

class SystemThemesManager
  def self.sync!
    Theme::CORE_THEMES.keys.each { |theme_name| sync_theme!(theme_name) }
  end

  def self.sync_theme!(theme_name)
    theme_id = Theme::CORE_THEMES[theme_name]
    raise Discourse::InvalidParameters unless theme_id

    theme_dir = "#{Rails.root.join("themes/#{theme_name}")}"

    is_initial_install = !Theme.exists?(id: theme_id)

    before_save =
      if is_initial_install && theme_id == Theme::CORE_THEMES["horizon"]
        ->(t) { t.dark_color_scheme = t.color_schemes.find { |s| s.name == "Horizon Dark" } }
      end

    theme =
      RemoteTheme.import_theme_from_directory(
        theme_dir,
        theme_id: theme_id,
        allow_out_of_sequence_migration: !is_initial_install,
        before_save: before_save,
      )

    theme.update_column(:enabled, true) unless theme.enabled?

    Stylesheet::Manager.clear_theme_cache!
  end

  def self.seed_test_themes!
    Theme::CORE_THEMES.each do |theme_name, theme_id|
      about_path = Rails.root.join("themes", theme_name, "about.json")
      theme_info = JSON.parse(File.read(about_path))

      theme = Theme.find_by(id: theme_id)
      is_initial_install = theme.nil?
      theme ||=
        Theme.new(
          id: theme_id,
          user_id: Discourse.system_user.id,
          name: theme_info["name"],
          auto_update: false,
        )

      theme.component = theme_info["component"].to_s == "true"
      theme.skip_child_components_update = true

      settings_path = Rails.root.join("themes", theme_name, "settings.yml")
      theme_settings = File.exist?(settings_path) ? YAML.safe_load_file(settings_path) : nil
      theme_settings ||= {}

      ThemeModifierSet.modifiers.each_key do |modifier_name|
        value = theme_info.dig("modifiers", modifier_name.to_s)
        if Hash === value && value["type"] == "setting"
          setting_name = value["value"]
          theme.theme_modifier_set.add_theme_setting_modifier(modifier_name, setting_name)
          setting = theme_settings[setting_name]
          default_value = setting.is_a?(Hash) ? setting["default"] : setting
          theme.theme_modifier_set.refresh_theme_setting_modifiers(
            target_setting_name: setting_name,
            target_setting_value: default_value,
          )
        else
          theme.theme_modifier_set.public_send(:"#{modifier_name}=", value)
        end
      end

      theme.transaction do
        if !theme.component
          RemoteTheme.new.update_theme_color_schemes(theme, theme_info["color_schemes"])
        end
        if is_initial_install && theme_id == Theme::CORE_THEMES["horizon"]
          theme.dark_color_scheme = theme.color_schemes.find { |s| s.name == "Horizon Dark" }
        end
        theme.save!
      end

      theme.update_column(:enabled, true) unless theme.enabled?
    end
  end

  # Don't want user history created from theme site setting changes
  # from system themes polluting specs.
  def self.clear_system_theme_user_history!
    return if !Rails.env.test?

    Theme::CORE_THEMES.each_key do |theme_name|
      UserHistory
        .where(action: UserHistory.actions[:change_theme_site_setting])
        .where("subject ILIKE :theme_name", theme_name: "#{theme_name}:%")
        .destroy_all
    end
  end
end
