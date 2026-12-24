# frozen_string_literal: true

RSpec.describe TestLocalProcessProvider do
  it "restores modified settings and TEST_OVERRIDES" do
    SiteSetting.title = "Mutated Title"
    SiteSetting.min_post_length = 42

    SiteSetting.provider.reset!

    expect(SiteSetting.title).not_to eq("Mutated Title")
    expect(SiteSetting.min_post_length).to eq(5)
    expect(SiteSetting.modified).to eq(TestLocalProcessProvider::TEST_OVERRIDES)
  end

  it "resets mutated themeable site settings back to defaults" do
    theme_id = Theme.not_components.pick(:id)
    original = SiteSetting.theme_site_settings.dig(theme_id, :enable_welcome_banner)

    SiteSetting.change_themeable_site_setting(theme_id, :enable_welcome_banner, !original)
    SiteSetting.provider.reset!

    expect(SiteSetting.theme_site_settings.dig(theme_id, :enable_welcome_banner)).to eq(original)
  end

  it "falls back to full refresh when SiteSettingGroup rows exist" do
    group = Fabricate(:group)
    SiteSettingGroup.create!(name: "enable_welcome_banner", group_ids: group.id.to_s)

    SiteSetting.provider.reset!
    expect(SiteSetting.site_setting_group_ids[:enable_welcome_banner]).to eq([group.id])

    SiteSettingGroup.where(name: "enable_welcome_banner").delete_all
    SiteSetting.provider.reset!
    expect(SiteSetting.site_setting_group_ids[:enable_welcome_banner]).to be_nil
  end

  it "falls back to full refresh when ThemeSiteSetting rows exist" do
    theme = Fabricate(:theme)
    ThemeSiteSetting.create!(
      theme: theme,
      name: "enable_welcome_banner",
      data_type: SiteSettings::TypeSupervisor.types[:bool],
      value: "f",
    )

    SiteSetting.provider.reset!
    expect(SiteSetting.theme_site_settings.dig(theme.id, :enable_welcome_banner)).to eq(false)

    ThemeSiteSetting.where(theme: theme).delete_all
    SiteSetting.provider.reset!
    expect(SiteSetting.theme_site_settings.dig(theme.id, :enable_welcome_banner)).to eq(true)
  end

  it "picks up defaults changed via set_regardless_of_locale" do
    original = SiteSetting.defaults[:min_search_term_length]
    begin
      SiteSetting.defaults.set_regardless_of_locale(:min_search_term_length, 1)
      SiteSetting.provider.reset!
      expect(SiteSetting.min_search_term_length).to eq(1)
    ensure
      SiteSetting.defaults.set_regardless_of_locale(:min_search_term_length, original)
      SiteSetting.provider.reset!
    end
  end

  it "reapplies shadowed GlobalSetting values on reset" do
    SiteSetting.shadowed_settings << :title
    GlobalSetting.stubs(:title).returns("Shadowed Title")

    SiteSetting.provider.reset!
    expect(SiteSetting.title).to eq("Shadowed Title")
  ensure
    SiteSetting.shadowed_settings.delete(:title)
    SiteSetting.provider.reset!
  end

  it "applies registered :site_setting_defaults modifiers on reset" do
    plugin_instance = Plugin::Instance.new
    modifier = ->(defaults) { defaults.merge(title: "Modified Default Title") }
    plugin_instance.register_modifier(:site_setting_defaults, &modifier)

    SiteSetting.provider.reset!
    expect(SiteSetting.title).to eq("Modified Default Title")
  ensure
    DiscoursePluginRegistry.unregister_modifier(plugin_instance, :site_setting_defaults, &modifier)
    SiteSetting.provider.reset!
  end

  it "clears memoized SiteSetting regex caches on reset" do
    SiteSetting.blocked_attachment_filenames = "secret.txt"
    expect(SiteSetting.blocked_attachment_filenames_regex).to match("secret.txt")

    SiteSetting.provider.reset!
    expect(SiteSetting.blocked_attachment_filenames_regex).not_to match("secret.txt")
  end
end
