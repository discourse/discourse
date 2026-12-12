# frozen_string_literal: true

RSpec.describe "Multisite SiteSettings", type: :multisite do
  before do
    @original_provider = SiteSetting.provider
    SiteSetting.provider = SiteSettings::DbProvider.new(SiteSetting)
  end

  after { SiteSetting.provider = @original_provider }

  describe "#default_locale" do
    it "returns the site's locale" do
      test_multisite_connection("default") { expect(SiteSetting.default_locale).to eq("en") }

      test_multisite_connection("second") do
        SiteSetting.default_locale = "zh_TW"

        expect(SiteSetting.default_locale).to eq("zh_TW")
      end

      test_multisite_connection("default") do
        expect(SiteSetting.default_locale).to eq("en")

        SiteSetting.default_locale = "ja"

        expect(SiteSetting.default_locale).to eq("ja")
      end

      test_multisite_connection("second") { expect(SiteSetting.default_locale).to eq("zh_TW") }
    end
  end

  describe "transforming defaults from plugin" do
    class TestFilterPlugInstance < Plugin::Instance
    end

    let(:plugin_instance) { TestFilterPlugInstance.new }

    it "can change defaults" do
      test_multisite_connection("default") { expect(SiteSetting.title).to eq("Discourse") }

      plugin_instance.register_modifier(:site_setting_defaults) do |defaults|
        defaults.merge({ title: "title for #{RailsMultisite::ConnectionManagement.current_db}" })
      end

      test_multisite_connection("default") do
        SiteSetting.refresh!
        expect(SiteSetting.title).to eq("title for default")
        SiteSetting.title = "overridden default title"
        expect(SiteSetting.title).to eq("overridden default title")
      end

      test_multisite_connection("second") do
        SiteSetting.refresh!
        expect(SiteSetting.title).to eq("title for second")
        SiteSetting.title = "overridden second title"
        expect(SiteSetting.title).to eq("overridden second title")
      end
    ensure
      DiscoursePluginRegistry.reset!
      test_multisite_connection("default") { SiteSetting.refresh! }
      test_multisite_connection("second") { SiteSetting.refresh! }
    end

    it "caches register_site_setting_default_overrides per multisite database" do
      provider =
        plugin_instance.register_site_setting_default_overrides do
          { title: "title for #{RailsMultisite::ConnectionManagement.current_db}" }
        end

      test_multisite_connection("default") do
        SiteSetting.refresh!
        expect(SiteSetting.defaults[:title]).to eq("title for default")
        expect(SiteSetting.title).to eq("title for default")
        SiteSetting.title = "overridden default title"
        expect(SiteSetting.title).to eq("overridden default title")
        SiteSetting.remove_override!(:title)
        expect(SiteSetting.title).to eq("title for default")
      end

      test_multisite_connection("second") do
        SiteSetting.refresh!
        expect(SiteSetting.defaults[:title]).to eq("title for second")
        expect(SiteSetting.title).to eq("title for second")
        SiteSetting.title = "overridden second title"
        expect(SiteSetting.title).to eq("overridden second title")
      end

      test_multisite_connection("default") do
        expect(SiteSetting.defaults[:title]).to eq("title for default")
        expect(SiteSetting.title).to eq("title for default")
      end
    ensure
      DiscoursePluginRegistry.site_setting_default_override_providers.delete(provider)
      test_multisite_connection("default") { SiteSetting.refresh! }
      test_multisite_connection("second") { SiteSetting.refresh! }
    end
  end

  describe "themeable site settings" do
    describe "#enable_welcome_banner" do
      it "returns the site's setting value" do
        test_multisite_connection("default") do
          expect(SiteSetting.enable_welcome_banner(theme_id: Theme.find_default.id)).to eq(true)
        end

        test_multisite_connection("second") do
          Fabricate(:theme_site_setting_with_service, name: "enable_welcome_banner", value: false)

          expect(SiteSetting.enable_welcome_banner(theme_id: Theme.find_default.id)).to eq(false)
        end

        test_multisite_connection("default") do
          expect(SiteSetting.enable_welcome_banner(theme_id: Theme.find_default.id)).to eq(true)
        end
      end
    end
  end
end
