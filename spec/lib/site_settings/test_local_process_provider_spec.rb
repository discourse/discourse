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
    queries = track_sql_queries { provider.reset!(capture_snapshots: true) }
    fast_state = capture_site_setting_state

    provider.reset!(full: true)
    full_state = capture_site_setting_state

    expect(queries).to be_empty
    expect(fast_state).to eq(full_state)
  end

  describe "#reset!" do
    it "matches full refresh after direct site setting mutations" do
      SiteSetting.title = "Custom Test Title"
      SiteSetting.min_post_length = 42
      SiteSetting.allow_uncategorized_topics = false
      SiteSetting.client_settings_hash
      SiteSetting.client_settings_json

      expect_fast_reset_matches_full_refresh
    end

    it "matches full refresh after provider save and destroy calls" do
      provider.save(:title, "Saved Directly", SiteSettings::TypeSupervisor.types[:string])
      provider.destroy(:min_post_length)

      queries = track_sql_queries { provider.reset!(capture_snapshots: true) }
      fast_state = capture_site_setting_state

      expect(queries).to be_empty
      expect(provider.find(:title)).to be_nil
      expect(provider.find(:min_post_length).value).to eq("5")

      provider.reset!(full: true)
      expect(fast_state).to eq(capture_site_setting_state)
    end

    it "matches full refresh after changing default_locale" do
      SiteSetting.default_locale = "fr"
      expect(SiteSetting.default_locale).to eq("fr")

      expect_fast_reset_matches_full_refresh
    end

    it "captures transaction database records once and reuses them with zero SQL queries" do
      group = Fabricate(:group)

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

        provider.reset!(capture_snapshots: true)

        expect(SiteSetting.site_setting_group_ids[:enable_upload_debug_mode]).to eq([group.id])
        expect(SiteSetting.theme_site_settings[theme.id][:enable_welcome_banner]).to eq(false)

        SiteSetting.title = "Mutated Inside Transaction"
        SiteSetting.site_setting_group_ids[:enable_upload_debug_mode] << 999
        SiteSetting.site_setting_group_ids[:temporary_setting] = [999]
        SiteSetting.theme_site_settings[theme.id][:enable_welcome_banner] = true

        queries = track_sql_queries { provider.reset!(capture_snapshots: true) }
        fast_state = capture_site_setting_state

        expect(queries).to be_empty
        expect(SiteSetting.site_setting_group_ids[:enable_upload_debug_mode]).to eq([group.id])
        expect(SiteSetting.theme_site_settings[theme.id][:enable_welcome_banner]).to eq(false)

        provider.reset!(full: true)
        expect(fast_state).to eq(capture_site_setting_state)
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

        provider.reset!(capture_snapshots: true)
        expect(SiteSetting.theme_site_settings).to have_key(created_theme_id)
        expect(SiteSetting.site_setting_group_ids[:enable_upload_debug_mode]).to eq([group.id])

        raise ActiveRecord::Rollback
      ensure
        provider.leave_transaction
      end

      queries = track_sql_queries { provider.reset!(capture_snapshots: true) }
      fast_state = capture_site_setting_state

      expect(queries).to be_empty
      expect(SiteSetting.theme_site_settings).not_to have_key(created_theme_id)
      expect(SiteSetting.site_setting_group_ids).not_to have_key(:enable_upload_debug_mode)

      provider.reset!(full: true)
      expect(fast_state).to eq(capture_site_setting_state)
    end

    it "invalidates snapshots when defaults are changed via set_regardless_of_locale" do
      original_default = SiteSetting.defaults[:suggested_topics_max_days_old]

      begin
        SiteSetting.defaults.set_regardless_of_locale(:suggested_topics_max_days_old, 30)
        provider.reset!(capture_snapshots: true)

        expect(SiteSetting.suggested_topics_max_days_old).to eq(30)
        expect_fast_reset_matches_full_refresh
      ensure
        SiteSetting.defaults.set_regardless_of_locale(
          :suggested_topics_max_days_old,
          original_default,
        )
      end
    end

    it "falls back to full refresh when full: true is passed" do
      SiteSetting.title = "Before Full Reset"

      queries = track_sql_queries { provider.reset!(full: true, capture_snapshots: true) }

      expect(queries).not_to be_empty
      expect(SiteSetting.title).to eq(SiteSetting.defaults[:title])
    end

    it "falls back to full refresh when GlobalSetting.skip_db? or skip_redis? is true" do
      GlobalSetting.stubs(:skip_db?).returns(true)
      provider.reset!(capture_snapshots: true)
      expect(SiteSetting.theme_site_settings).to eq({})
      expect(SiteSetting.site_setting_group_ids).to eq({})
      GlobalSetting.unstub(:skip_db?)

      GlobalSetting.stubs(:skip_redis?).returns(true)
      provider.reset!(capture_snapshots: true)
      expect(SiteSetting.theme_site_settings).to eq({})
      expect(SiteSetting.site_setting_group_ids).to eq({})
      GlobalSetting.unstub(:skip_redis?)

      expect_fast_reset_matches_full_refresh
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

      provider.reset!(capture_snapshots: true)

      expect(SiteSetting.suggested_topics_max_days_old).to eq(1000)
      expect(
        SiteSetting.defaults.instance_variable_get(:@active_upcoming_change_overrides),
      ).to include(:enable_upload_debug_mode)

      clear_mocked_upcoming_change_metadata
      clear_mocked_upcoming_change_default_overrides
      provider.reset!(capture_snapshots: true)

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
        provider.reset!(capture_snapshots: true)
        expect(SiteSetting.title).to eq("Modifier Default Title")
      ensure
        DiscoursePluginRegistry.unregister_modifier(
          plugin_instance,
          :site_setting_defaults,
          &modifier
        )
      end

      provider.reset!(capture_snapshots: true)
      expect(SiteSetting.title).to eq(SiteSetting.defaults[:title])
    end

    it "falls back to full refresh when shadowed_settings changes" do
      original_title = SiteSetting.defaults[:title]
      GlobalSetting.stubs(:title).returns("Shadowed Global Title")
      SiteSetting.shadowed_settings << :title

      begin
        provider.reset!(capture_snapshots: true)
        expect(SiteSetting.title).to eq("Shadowed Global Title")
      ensure
        SiteSetting.shadowed_settings.delete(:title)
      end

      provider.reset!(capture_snapshots: true)
      expect(SiteSetting.title).to eq(original_title)
    end

    it "restores active upcoming change overrides on fast reset" do
      mock_upcoming_change_metadata(
        enable_upload_debug_mode: {
          impact: "other,developers",
          status: :alpha,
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

      begin
        provider.invalidate_snapshots!
        provider.reset!(capture_snapshots: true)

        original_default = SiteSetting.suggested_topics_max_days_old
        SiteSetting.enable_upload_debug_mode = true
        expect(SiteSetting.suggested_topics_max_days_old).to eq(1000)

        queries = track_sql_queries { provider.reset!(capture_snapshots: true) }
        fast_state = capture_site_setting_state

        expect(queries).to be_empty
        expect(SiteSetting.enable_upload_debug_mode).to eq(false)
        expect(SiteSetting.suggested_topics_max_days_old).to eq(original_default)
        expect(
          SiteSetting.defaults.instance_variable_get(:@active_upcoming_change_overrides),
        ).not_to include(:enable_upload_debug_mode)

        provider.reset!(full: true)
        expect(fast_state).to eq(capture_site_setting_state)
      ensure
        clear_mocked_upcoming_change_metadata
        clear_mocked_upcoming_change_default_overrides
        provider.invalidate_snapshots!
      end
    end

    it "keeps using the snapshot when upcoming_change_metadata is enriched with display keys" do
      mock_upcoming_change_metadata(
        enable_upload_debug_mode: {
          impact: "other,developers",
          status: :alpha,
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

      begin
        provider.invalidate_snapshots!
        provider.reset!(capture_snapshots: true)

        metadata = SiteSetting.upcoming_change_metadata[:enable_upload_debug_mode]
        metadata[:image] = { url: "http://test.localhost/test.png", width: 100, height: 100 }
        metadata[:enabled_for] = "everyone"

        expect_fast_reset_matches_full_refresh
      ensure
        clear_mocked_upcoming_change_metadata
        clear_mocked_upcoming_change_default_overrides
        provider.invalidate_snapshots!
      end
    end

    it "does not bake rolled back records into shared snapshots on mid example reset!" do
      temporary_theme_id = nil

      ActiveRecord::Base.transaction(requires_new: true) do
        theme = Fabricate(:theme)
        temporary_theme_id = theme.id

        provider.reset!(full: true)
        provider.reset!

        expect(SiteSetting.theme_site_settings).to have_key(temporary_theme_id)
        raise ActiveRecord::Rollback
      end

      provider.reset!(capture_snapshots: true)

      expect(SiteSetting.theme_site_settings).not_to have_key(temporary_theme_id)
    end
  end

  if ENV["PREFABRICATION"] != "0"
    context "with TestProf::BeforeAll prefabrication", order: :defined do
      fab!(:group)
      fab!(:theme)
      fab!(:site_setting_group) do
        SiteSettingGroup.create!(name: "enable_upload_debug_mode", group_ids: group.id.to_s)
      end
      fab!(:theme_site_setting) do
        ThemeSiteSetting.create!(
          theme: theme,
          name: "enable_welcome_banner",
          data_type: SiteSettings::TypeSupervisor.types[:bool],
          value: "f",
        )
      end

      it "captures prefabricated records on the first example" do
        expect(SiteSetting.site_setting_group_ids[:enable_upload_debug_mode]).to eq([group.id])
        expect(SiteSetting.theme_site_settings[theme.id][:enable_welcome_banner]).to eq(false)

        SiteSetting.site_setting_group_ids[:enable_upload_debug_mode] << 999
        SiteSetting.theme_site_settings[theme.id][:enable_welcome_banner] = true
      end

      it "restores prefabricated records on subsequent examples with zero SQL queries" do
        expect(SiteSetting.site_setting_group_ids[:enable_upload_debug_mode]).to eq([group.id])
        expect(SiteSetting.theme_site_settings[theme.id][:enable_welcome_banner]).to eq(false)

        queries = track_sql_queries { provider.reset!(capture_snapshots: true) }
        expect(queries).to be_empty
      end
    end
  end
end
