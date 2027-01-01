# frozen_string_literal: true

RSpec.describe TestLocalProcessProvider do
  let(:provider) { SiteSetting.provider }

  def capture_site_setting_state
    {
      current: SiteSetting.current.deep_dup,
      modified: SiteSetting.modified.deep_dup,
      uploads: SiteSetting.send(:uploads).dup,
      site_setting_group_ids: SiteSetting.site_setting_group_ids.deep_dup,
      theme_site_settings: SiteSetting.theme_site_settings.deep_dup,
      client_settings_hash: SiteSetting.client_settings_hash.deep_dup,
      client_settings_json: SiteSetting.client_settings_json.dup,
      active_upcoming_change_overrides:
        SiteSetting.defaults.instance_variable_get(:@active_upcoming_change_overrides).dup,
    }
  end

  def expect_fast_reset_matches_full_refresh
    provider.reset!
    fast_state = capture_site_setting_state

    provider.reset!(full: true)
    full_state = capture_site_setting_state

    expect(fast_state).to eq(full_state)
  end

  describe "#reset!" do
    it "matches full refresh after direct site setting mutations" do
      SiteSetting.title = "Custom Test Title"
      SiteSetting.min_post_length = 42
      SiteSetting.allow_uncategorized_topics = false
      SiteSetting.client_settings_hash
      SiteSetting.client_settings_json

      queries = track_sql_queries { provider.reset! }
      fast_state = capture_site_setting_state

      provider.reset!(full: true)
      full_state = capture_site_setting_state

      expect(queries).to be_empty
      expect(fast_state).to eq(full_state)
    end

    it "matches full refresh after provider save and destroy calls" do
      provider.save(:title, "Saved Directly", SiteSettings::TypeSupervisor.types[:string])
      provider.destroy(:min_post_length)

      expect_fast_reset_matches_full_refresh
    end

    it "matches full refresh after changing default_locale" do
      SiteSetting.default_locale = "fr"
      expect(SiteSetting.default_locale).to eq("fr")

      expect_fast_reset_matches_full_refresh
    end

    it "captures transaction database records once and reuses them with zero SQL queries" do
      group = Fabricate(:group)
      theme = nil

      provider.enter_transaction
      begin
        SiteSettingGroup.create!(name: "enable_upload_debug_mode", group_ids: group.id.to_s)
        theme = Fabricate(:theme)
        ThemeSiteSetting.create!(
          theme: theme,
          name: "enable_welcome_banner",
          data_type: SiteSettings::TypeSupervisor.types[:bool],
          value: "f",
        )

        provider.reset!

        expect(SiteSetting.site_setting_group_ids[:enable_upload_debug_mode]).to eq([group.id])
        expect(SiteSetting.theme_site_settings[theme.id][:enable_welcome_banner]).to eq(false)

        SiteSetting.title = "Mutated Inside Transaction"
        SiteSetting.site_setting_group_ids[:temporary_setting] = [999]
        SiteSetting.theme_site_settings[theme.id][:enable_welcome_banner] = true

        queries = track_sql_queries { provider.reset! }
        fast_state = capture_site_setting_state

        provider.reset!(full: true)
        full_state = capture_site_setting_state

        expect(queries).to be_empty
        expect(fast_state).to eq(full_state)
      ensure
        provider.leave_transaction
      end
    end

    it "restores parent database snapshot after leave_transaction rollback" do
      group = Fabricate(:group)
      created_theme_id = nil

      ActiveRecord::Base.transaction(requires_new: true) do
        provider.enter_transaction
        SiteSettingGroup.create!(name: "enable_upload_debug_mode", group_ids: group.id.to_s)
        theme = Fabricate(:theme)
        created_theme_id = theme.id
        ThemeSiteSetting.create!(
          theme: theme,
          name: "enable_welcome_banner",
          data_type: SiteSettings::TypeSupervisor.types[:bool],
          value: "f",
        )

        provider.reset!
        expect(SiteSetting.theme_site_settings).to have_key(created_theme_id)
        expect(SiteSetting.site_setting_group_ids[:enable_upload_debug_mode]).to eq([group.id])

        raise ActiveRecord::Rollback
      ensure
        provider.leave_transaction
      end

      queries = track_sql_queries { provider.reset! }
      fast_state = capture_site_setting_state

      expect(queries).to be_empty
      expect(SiteSetting.theme_site_settings).not_to have_key(created_theme_id)
      expect(SiteSetting.site_setting_group_ids).not_to have_key(:enable_upload_debug_mode)

      provider.reset!(full: true)
      expect(fast_state).to eq(capture_site_setting_state)
    end

    it "invalidates snapshots when defaults are changed via set_regardless_of_locale" do
      original_default = SiteSetting.defaults[:min_search_term_length]

      begin
        SiteSetting.defaults.set_regardless_of_locale(:min_search_term_length, 1)
        provider.reset!

        expect(SiteSetting.min_search_term_length).to eq(1)
        expect_fast_reset_matches_full_refresh
      ensure
        SiteSetting.defaults.set_regardless_of_locale(:min_search_term_length, original_default)
      end
    end

    it "falls back to full refresh when full: true is passed" do
      SiteSetting.title = "Before Full Reset"

      queries = track_sql_queries { provider.reset!(full: true) }

      expect(queries).not_to be_empty
      expect(SiteSetting.title).to eq(SiteSetting.defaults[:title])
    end

    it "falls back to full refresh when upcoming_change_default_overrides are mocked" do
      mock_upcoming_change_metadata(
        enable_upload_debug_mode: {
          impact: "other,developers",
          status: :permanent,
          impact_type: "other",
          impact_role: "developers",
        },
      )
      mock_upcoming_change_default_overrides(
        suggested_topics_max_days_old: {
          upcoming_change: :enable_upload_debug_mode,
          new_default: 1000,
        },
      )

      provider.reset!

      expect(SiteSetting.suggested_topics_max_days_old).to eq(1000)
      expect(
        SiteSetting.defaults.instance_variable_get(:@active_upcoming_change_overrides),
      ).to include(:enable_upload_debug_mode)

      clear_mocked_upcoming_change_metadata
      clear_mocked_upcoming_change_default_overrides
      provider.reset!

      expect(SiteSetting.suggested_topics_max_days_old).to eq(
        SiteSetting.defaults[:suggested_topics_max_days_old],
      )
      expect(
        SiteSetting.defaults.instance_variable_get(:@active_upcoming_change_overrides),
      ).not_to include(:enable_upload_debug_mode)
    end

    it "falls back to full refresh when a site_setting_defaults modifier is registered" do
      plugin_instance = Class.new(Plugin::Instance).new
      modifier = proc { |defaults| defaults.merge(title: "Modifier Default Title") }
      plugin_instance.register_modifier(:site_setting_defaults, &modifier)

      begin
        provider.reset!
        expect(SiteSetting.title).to eq("Modifier Default Title")
      ensure
        DiscoursePluginRegistry.unregister_modifier(
          plugin_instance,
          :site_setting_defaults,
          &modifier
        )
      end

      provider.reset!
      expect(SiteSetting.title).to eq(SiteSetting.defaults[:title])
    end

    it "falls back to full refresh when shadowed_settings changes" do
      original_title = SiteSetting.defaults[:title]
      GlobalSetting.stubs(:title).returns("Shadowed Global Title")
      SiteSetting.shadowed_settings << :title

      begin
        provider.reset!
        expect(SiteSetting.title).to eq("Shadowed Global Title")
      ensure
        SiteSetting.shadowed_settings.delete(:title)
      end

      provider.reset!
      expect(SiteSetting.title).to eq(original_title)
    end

    it "restores active upcoming change overrides on fast reset" do
      setting_name, override = SiteSetting.upcoming_change_default_overrides.first
      upcoming_change = override[:upcoming_change]
      initial_value = SiteSetting.public_send(upcoming_change)

      SiteSetting.public_send("#{upcoming_change}=", !initial_value)

      queries = track_sql_queries { provider.reset! }
      fast_state = capture_site_setting_state

      provider.reset!(full: true)
      full_state = capture_site_setting_state

      expect(queries).to be_empty
      expect(SiteSetting.public_send(upcoming_change)).to eq(initial_value)
      expect(SiteSetting.public_send(setting_name)).to eq(full_state[:current][setting_name])
      expect(fast_state).to eq(full_state)
    end

    it "keeps using the snapshot when upcoming_change_metadata is enriched with display keys" do
      change_name = SiteSetting.upcoming_change_default_overrides.values.first[:upcoming_change]
      metadata = SiteSetting.upcoming_change_metadata[change_name]
      had_image = metadata.key?(:image)
      had_enabled_for = metadata.key?(:enabled_for)
      original_image = metadata[:image]
      original_enabled_for = metadata[:enabled_for]

      begin
        metadata[:image] = { url: "http://test.localhost/test.png", width: 100, height: 100 }
        metadata[:enabled_for] = "everyone"

        queries = track_sql_queries { provider.reset! }
        fast_state = capture_site_setting_state

        provider.reset!(full: true)
        full_state = capture_site_setting_state

        expect(queries).to be_empty
        expect(fast_state).to eq(full_state)
      ensure
        if had_image
          metadata[:image] = original_image
        else
          metadata.delete(:image)
        end

        if had_enabled_for
          metadata[:enabled_for] = original_enabled_for
        else
          metadata.delete(:enabled_for)
        end
      end
    end
  end
end
