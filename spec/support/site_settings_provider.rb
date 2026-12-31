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
  end

  def reset!
    clear
    @overrides.each { |name, value, type| save(name, value.dup, type) }
    SiteSetting.refresh!(clear_caches: false)
    SiteSetting.send(:clear_cache!, expire_theme_site_setting_cache: false)
    SiteSetting.modified.merge!(TEST_OVERRIDES)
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
end
