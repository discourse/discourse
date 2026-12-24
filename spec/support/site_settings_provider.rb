# frozen_string_literal: true

# In-memory site-settings storage provider for specs, replacing the DB-backed
# one. `install!` is called from before(:suite) after plugins/themes/settings
# have loaded — ordering matters, so the call stays in rails_helper.
class TestLocalProcessProvider < SiteSettings::LocalProcessProvider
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
    @rb_overrides =
      @overrides.to_h do |name, value, type|
        [name, SiteSetting.type_supervisor.to_rb_value(name, value, type)]
      end
  end

  def reset!
    clear
    @overrides.each { |name, value, type| save(name, value.dup, type) }

    if !fast_reset_available?
      full_reset!
      return
    end

    should_full_reset = false

    SiteSetting.mutex.synchronize do
      has_setting_groups, has_theme_settings, theme_ids = DB.query_single(<<~SQL)
          SELECT
            EXISTS (SELECT 1 FROM site_setting_groups),
            EXISTS (SELECT 1 FROM theme_site_settings),
            ARRAY(SELECT id FROM themes WHERE component = false)
        SQL

      if has_setting_groups || has_theme_settings
        should_full_reset = true
        next
      end

      SiteSetting.ensure_listen_for_changes

      defaults_view = SiteSetting.defaults.all(nil, include_upcoming_changes_overrides: false)
      defaults_view.merge!(@rb_overrides)
      SiteSetting.shadowed_settings.each do |setting_name|
        defaults_view[setting_name] = GlobalSetting.public_send(setting_name)
      end
      defaults_view.transform_values! { |v| v.is_a?(String) ? v.dedup : v }

      SiteSetting.current.replace(defaults_view)
      SiteSetting.modified.replace(TEST_OVERRIDES)
      SiteSetting.site_setting_group_ids.clear
      SiteSetting.send(:uploads).clear
      SiteSetting.send(:apply_upcoming_change_default_overrides!)

      theme_defaults = SiteSetting.defaults.all.slice(*SiteSetting.themeable_site_settings)
      SiteSetting.theme_site_settings.clear
      theme_ids.each { |id| SiteSetting.theme_site_settings[id] = theme_defaults.dup }

      SiteSetting.send(:clear_cache!, expire_theme_site_setting_cache: true, theme_ids:)
    end

    full_reset! if should_full_reset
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

    SiteSetting.provider = new
  end

  private

  def fast_reset_available?
    !GlobalSetting.skip_redis? && !GlobalSetting.skip_db? && SiteSetting.provider.equal?(self)
  end

  def full_reset!
    SiteSetting.refresh!
    SiteSetting.modified.merge!(TEST_OVERRIDES)
  end
end
