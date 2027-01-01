# frozen_string_literal: true

# In-memory site-settings storage provider for specs, replacing the DB-backed
# one. `install!` is called from before(:suite) after plugins/themes/settings
# have loaded — ordering matters, so the call stays in rails_helper.
class TestLocalProcessProvider < SiteSettings::LocalProcessProvider
  module DefaultsInvalidation
    def load_setting(...)
      super
    ensure
      provider = SiteSetting.provider
      provider.invalidate_snapshots! if provider.respond_to?(:invalidate_snapshots!)
    end

    def set_regardless_of_locale(...)
      super
    ensure
      provider = SiteSetting.provider
      provider.invalidate_snapshots! if provider.respond_to?(:invalidate_snapshots!)
    end
  end

  # Set some standard overrides for tests. Some for performance, some to make the tests easier,
  # and some because their default was changed, and we didn't want to refactor all the relevant specs.
  TEST_OVERRIDES = {
    s3_upload_bucket: "bucket",
    min_post_length: 5,
    min_first_post_length: 5,
    min_personal_message_post_length: 10,
    download_remote_images_to_local: false,
    unique_posts_mins: 0,
    max_consecutive_replies: 0,
    allow_uncategorized_topics: true,
    # very expensive IO operations
    automatically_download_gravatars: false,
  }.freeze

  attr_accessor :current_site

  def initialize
    super
    self.current_site = "test"
    @overrides =
      TEST_OVERRIDES.map do |name, value|
        [name, *SiteSetting.type_supervisor.to_db_value(name, value)]
      end
    @settings_snapshot = nil
    @database_snapshots = [nil]
  end

  def reset!(full: false, capture_snapshots: false)
    reset_storage!

    if !capture_snapshots || !can_use_snapshot?(full:)
      if full || Rails.configuration.multisite ||
           (!GlobalSetting.skip_db? && !ActiveRecord::Base.connection.transaction_open?)
        @database_snapshots.fill(nil)
      end
      return full_refresh!
    end

    if @settings_snapshot.nil?
      full_refresh!
      @settings_snapshot = capture_settings_snapshot
      @database_snapshots[-1] = capture_database_snapshot
      return
    end

    restore_settings_snapshot(@settings_snapshot)
    restore_or_capture_database_snapshot
  end

  def enter_transaction
    @database_snapshots.push(nil)
  end

  def leave_transaction
    @database_snapshots.pop if @database_snapshots.size > 1
  end

  def invalidate_snapshots!
    @settings_snapshot = nil
    @database_snapshots.fill(nil)
  end

  # We nuke the DB storage provider from site settings, so we yank out the
  # existing (seeded) settings and pretend they're defaults, then swap in this
  # in-memory provider.
  def self.install!
    SiteSetting.current.each do |k, v|
      # skip setting defaults for settings that are in unloaded plugins
      SiteSetting.defaults.set_regardless_of_locale(k, v) if SiteSetting.respond_to? k
    end

    # Gravatar downloads hit the network, so force the default off.
    SiteSetting.defaults.set_regardless_of_locale(:automatically_download_gravatars, false)

    unless SiteSetting.defaults.singleton_class < DefaultsInvalidation
      SiteSetting.defaults.singleton_class.prepend(DefaultsInvalidation)
    end

    SiteSetting.provider = new
  end

  private

  def reset_storage!
    clear
    @overrides.each { |name, value, type| save(name, value.dup, type) }
  end

  def full_refresh!
    active_upcoming_change_overrides.clear
    SiteSetting.refresh!(clear_caches: false)
    SiteSetting.clear_cache!
    SiteSetting.modified.merge!(TEST_OVERRIDES)
  end

  def can_use_snapshot?(full:)
    return false if full
    return false if SiteSetting.provider != self || current_site != "test"
    return false if Rails.configuration.multisite
    return false if GlobalSetting.skip_db? || GlobalSetting.skip_redis?
    return false if !ActiveRecord::Base.connection.transaction_open?
    if DiscoursePluginRegistry.instance_variable_get(:@modifiers)&.[](:site_setting_defaults)&.any?
      return false
    end

    if @settings_snapshot
      return false if SiteSetting.shadowed_settings != @settings_snapshot[:shadowed_settings]
      if @settings_snapshot[:shadowed_values].any? { |name, value|
           GlobalSetting.public_send(name) != value
         }
        return false
      end
      if SiteSetting.upcoming_change_default_overrides !=
           @settings_snapshot[:upcoming_change_default_overrides]
        return false
      end
      statuses = @settings_snapshot[:upcoming_change_override_statuses]
      return false if upcoming_change_override_statuses_changed?(statuses)
    end

    true
  end

  def capture_settings_snapshot
    current_copy, mutable_current_keys = copy_settings_hash(SiteSetting.current)
    modified_copy, mutable_modified_keys = copy_settings_hash(SiteSetting.modified)

    {
      current: current_copy,
      mutable_current_keys:,
      modified: modified_copy,
      mutable_modified_keys:,
      active_upcoming_change_overrides: active_upcoming_change_overrides.dup,
      shadowed_settings: SiteSetting.shadowed_settings.dup,
      shadowed_values:
        SiteSetting.shadowed_settings.to_h do |name|
          [name, deep_copy(GlobalSetting.public_send(name))]
        end,
      upcoming_change_default_overrides: deep_copy(SiteSetting.upcoming_change_default_overrides),
      upcoming_change_override_statuses: capture_upcoming_change_override_statuses,
    }
  end

  def capture_upcoming_change_override_statuses
    SiteSetting
      .upcoming_change_default_overrides
      .values
      .each_with_object({}) do |override, state|
        change = override[:upcoming_change]
        metadata = SiteSetting.upcoming_change_metadata[change]
        if metadata.blank?
          state[change] = nil
          next
        end

        state[change] = {
          status: metadata[:status],
          requires_plugin_enabled: metadata[:requires_plugin_enabled] != false,
        }
      end
  end

  def upcoming_change_override_statuses_changed?(expected)
    expected.any? do |change, expected_state|
      metadata = SiteSetting.upcoming_change_metadata[change]
      if metadata.present?
        expected_state.nil? || metadata[:status] != expected_state[:status] ||
          (metadata[:requires_plugin_enabled] != false) != expected_state[:requires_plugin_enabled]
      else
        !expected_state.nil?
      end
    end
  end

  def restore_settings_snapshot(snapshot)
    SiteSetting.current.replace(snapshot[:current])
    snapshot[:mutable_current_keys].each do |key|
      SiteSetting.current[key] = deep_copy(snapshot[:current][key])
    end

    SiteSetting.modified.replace(snapshot[:modified])
    snapshot[:mutable_modified_keys].each do |key|
      SiteSetting.modified[key] = deep_copy(snapshot[:modified][key])
    end

    SiteSetting.send(:uploads).clear
    active_upcoming_change_overrides.replace(snapshot[:active_upcoming_change_overrides])
  end

  def restore_or_capture_database_snapshot
    if (snapshot = @database_snapshots[-1])
      expire_theme_cache =
        SiteSetting.theme_site_settings != snapshot[:theme_site_settings] &&
          ThemeSiteSetting.can_access_db?
      SiteSetting.site_setting_group_ids.replace(deep_copy(snapshot[:site_setting_group_ids]))
      SiteSetting.theme_site_settings.replace(deep_copy(snapshot[:theme_site_settings]))
    else
      SiteSetting.refresh_site_setting_group_ids!
      SiteSetting.refresh!(refresh_site_settings: false, clear_caches: false)
      @database_snapshots[-1] = capture_database_snapshot
      expire_theme_cache = ThemeSiteSetting.can_access_db?
    end

    SiteSetting.clear_cache!(
      expire_theme_site_setting_cache: expire_theme_cache,
      theme_ids: expire_theme_cache ? SiteSetting.theme_site_settings.keys : nil,
    )
  end

  def capture_database_snapshot
    {
      site_setting_group_ids: deep_copy(SiteSetting.site_setting_group_ids),
      theme_site_settings: deep_copy(SiteSetting.theme_site_settings),
    }
  end

  def active_upcoming_change_overrides
    SiteSetting.defaults.instance_variable_get(:@active_upcoming_change_overrides)
  end

  def copy_settings_hash(hash)
    copy = hash.dup
    mutable_keys = []
    copy.each do |key, value|
      if value.is_a?(Array) || value.is_a?(Hash) || (value.is_a?(String) && !value.frozen?)
        copy[key] = deep_copy(value)
        mutable_keys << key
      end
    end
    [copy, mutable_keys]
  end

  def deep_copy(value)
    case value
    when Hash
      value.transform_values { |item| deep_copy(item) }
    when Array
      value.map { |item| deep_copy(item) }
    when String
      value.frozen? ? value : value.dup
    else
      value
    end
  end
end
