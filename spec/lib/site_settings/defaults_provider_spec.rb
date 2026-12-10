# frozen_string_literal: true

RSpec.describe SiteSettings::DefaultsProvider do
  let(:provider_local) { SiteSettings::LocalProcessProvider.new }

  before { MessageBus.off }

  after { MessageBus.on }

  let(:settings) { new_settings(provider_local) }

  describe ".db_all" do
    it "can collect values from db" do
      settings.provider.save("try_a", 1, SiteSetting.types[:integer])
      settings.provider.save("try_b", 2, SiteSetting.types[:integer])
      expect(settings.defaults.db_all.count).to eq 2
    end
  end

  describe "expose default cache according to locale" do
    before do
      settings.setting(:test_override, "default", locale_default: { zh_CN: "cn" })
      settings.setting(:test_boolean_override, true, locale_default: { zh_CN: false })
      settings.setting(:test_default, "test", regex: '^\S+$')
      settings.refresh!
    end

    describe ".all" do
      it "returns all values according to locale" do
        expect(settings.defaults.all).to eq(
          test_override: "default",
          test_default: "test",
          test_boolean_override: true,
        )
        expect(settings.defaults.all("zh_CN")).to eq(
          test_override: "cn",
          test_default: "test",
          test_boolean_override: false,
        )
      end
    end

    describe ".get" do
      it "returns the default value to a site setting" do
        expect(settings.defaults.get(:test_override)).to eq "default"
      end

      it "accepts a string as the parameters" do
        expect(settings.defaults.get("test_override")).to eq "default"
      end

      it "returns the locale_default value if it exists" do
        expect(settings.defaults.get(:test_override, :zh_CN)).to eq "cn"
        expect(settings.defaults.get(:test_override, :de)).to eq "default"
        expect(settings.defaults.get(:test_default, :zh_CN)).to eq "test"
      end

      it "returns the correct locale_default for boolean site settings" do
        expect(settings.defaults.get(:test_boolean_override, :zh_CN)).to eq false
      end

      it "does not merge with locale default if locale matches default locale" do
        Hash.any_instance.expects(:merge).never
        expect(settings.defaults.get(:test_default, :en)).to eq "test"
      end
    end

    describe ".all_clean" do
      it "returns all values according to locale" do
        expect(settings.defaults.all_clean).to eq(
          test_override: "default",
          test_default: "test",
          test_boolean_override: true,
        )
        expect(settings.defaults.all_clean("zh_CN")).to eq(
          test_override: "cn",
          test_default: "test",
          test_boolean_override: false,
        )
      end

      it "does not merge with DEFAULT_LOCALE if locale matches default locale" do
        Hash.any_instance.expects(:merge).never
        expect(settings.defaults.all_clean("en")).to eq(
          test_override: "default",
          test_default: "test",
          test_boolean_override: true,
        )
      end
    end

    describe ".set_regardless_of_locale" do
      let(:val) { "env_overridden" }

      it "sets the default value to a site setting regardless the locale" do
        settings.defaults.set_regardless_of_locale(:test_override, val)
        expect(settings.defaults.get(:test_override)).to eq val
        expect(settings.defaults.get(:test_override, "zh_CN")).to eq val
      end

      it "handles the string" do
        settings.defaults.set_regardless_of_locale("test_override", val)
        expect(settings.defaults.get(:test_override)).to eq val
      end

      it "converts the data type" do
        settings.defaults.set_regardless_of_locale(:test_override, 1)
        expect(settings.defaults.get(:test_override)).to eq "1"
      end

      it "raises when the setting does not exists" do
        expect { settings.defaults.set_regardless_of_locale(:not_exist, 1) }.to raise_error(
          ArgumentError,
        )
      end

      it "raises when the value is not valid" do
        expect {
          settings.defaults.set_regardless_of_locale(:test_default, "regex will fail")
        }.to raise_error(Discourse::InvalidParameters)
      end
    end
  end

  describe ".load_setting" do
    it "adds a setting to the cache correctly" do
      settings.defaults.load_setting("new_a", 1, zh_CN: 7)
      expect(settings.defaults[:new_a]).to eq 1
      expect(settings.defaults.get(:new_a, "zh_CN")).to eq 7
    end
  end

  describe ".has_setting?" do
    before do
      settings.setting(:r, 1)
      settings.setting(:question?, 1)
    end

    it "returns true when it's present in the cache" do
      expect(settings.defaults.has_setting?(:r)).to be_truthy
    end

    it '"responds when the arg is string' do
      expect(settings.defaults.has_setting?("r")).to be_truthy
    end

    it "default_locale always exists" do
      expect(settings.defaults.has_setting?(:default_locale)).to be_truthy
    end

    it "returns false when the key is not exist" do
      expect(settings.defaults.has_setting?("no_key")).to be_falsey
    end

    it "checks name with question mark" do
      expect(settings.defaults.has_setting?(:question)).to be_truthy
      expect(settings.defaults.has_setting?("question")).to be_truthy
    end
  end

  describe "plugin modifier" do
    before do
      settings.setting(:my_setting, "defaultval", locale_default: { zh_CN: "cn_default" })
      settings.setting(:other_setting, "otherval")
      settings.setting(:int_setting, 10)
      settings.setting(:bool_setting, true)
    end

    class TestFilterPlugInstance < Plugin::Instance
    end

    let(:plugin_instance) { TestFilterPlugInstance.new }
    let(:registered_override_providers) { [] }
    let(:registered_modifiers) { [] }

    after do
      registered_override_providers.each do |provider|
        DiscoursePluginRegistry.site_setting_default_override_providers.delete(provider)
      end
      registered_modifiers.each do |instance, name, block|
        DiscoursePluginRegistry.unregister_modifier(instance, name, &block)
      end
    end

    def register_override_provider(&block)
      provider = plugin_instance.register_site_setting_default_overrides(&block)
      registered_override_providers << provider
      provider
    end

    it "can change defaults" do
      expect(settings.defaults.get(:my_setting)).to eq "defaultval"
      expect(settings.defaults.all[:my_setting]).to eq "defaultval"

      block = proc { |defaults| defaults.merge({ my_setting: "overridden default" }) }
      plugin_instance.register_modifier(:site_setting_defaults, &block)
      registered_modifiers << [plugin_instance, :site_setting_defaults, block]

      expect(settings.defaults.get(:my_setting)).to eq "overridden default"
      expect(settings.defaults.all[:my_setting]).to eq "overridden default"
    end

    it "raises ArgumentError when register_site_setting_default_overrides is called without a block" do
      expect { plugin_instance.register_site_setting_default_overrides }.to raise_error(
        ArgumentError,
      )
    end

    it "evaluates register_site_setting_default_overrides on refresh! and caches them across reads" do
      calls = 0
      register_override_provider do
        calls += 1
        { my_setting: "overridden default", bool_setting: false }
      end

      settings.refresh!
      expect(calls).to eq(1)

      expect(settings.defaults.get(:my_setting)).to eq("overridden default")
      expect(settings.defaults.get(:my_setting, :zh_CN)).to eq("overridden default")
      expect(settings.defaults.get(:bool_setting)).to eq(false)
      expect(settings.defaults.get(:other_setting)).to eq("otherval")
      expect(settings.defaults.all[:my_setting]).to eq("overridden default")
      expect(settings.my_setting).to eq("overridden default")
      expect(settings.bool_setting).to eq(false)
      expect(calls).to eq(1)
    end

    it "coerces values via TypeSupervisor, normalizes string keys, and ignores unknown settings" do
      register_override_provider do
        { "int_setting" => "42", "bool_setting" => "false", "nonexistent_setting" => "ignored" }
      end

      settings.refresh!

      expect(settings.defaults.get(:int_setting)).to eq(42)
      expect(settings.defaults.get(:bool_setting)).to eq(false)
      expect(settings.defaults.all).not_to have_key(:nonexistent_setting)
      expect(settings.defaults.all).not_to have_key("int_setting")
    end

    it "composes multiple register_site_setting_default_overrides providers in registration order" do
      register_override_provider { { my_setting: "first", other_setting: "from_first" } }
      register_override_provider { nil }
      register_override_provider { { my_setting: "second", bool_setting: false } }

      settings.refresh!

      expect(settings.defaults.get(:my_setting)).to eq("second")
      expect(settings.defaults.get(:other_setting)).to eq("from_first")
      expect(settings.defaults.get(:bool_setting)).to eq(false)
    end

    it "composes register_site_setting_default_overrides before :site_setting_defaults" do
      register_override_provider do
        { my_setting: "from_overrides", other_setting: "from_overrides" }
      end

      block =
        proc { |defaults| defaults.merge(my_setting: "#{defaults[:my_setting]}_and_modifier") }
      plugin_instance.register_modifier(:site_setting_defaults, &block)
      registered_modifiers << [plugin_instance, :site_setting_defaults, block]

      settings.refresh!

      expect(settings.defaults.get(:my_setting)).to eq("from_overrides_and_modifier")
      expect(settings.defaults.get(:other_setting)).to eq("from_overrides")
    end

    it "skips nil values returned by providers" do
      register_override_provider { { my_setting: nil, int_setting: nil, bool_setting: nil } }

      settings.refresh!

      expect(settings.defaults.get(:my_setting)).to eq("defaultval")
      expect(settings.defaults.get(:int_setting)).to eq(10)
      expect(settings.defaults.get(:bool_setting)).to eq(true)
    end

    it "isolates cached overrides by provider.current_site" do
      site_a_provider = TestLocalProcessProvider.new
      site_a_provider.current_site = "site_a"
      site_settings = new_settings(site_a_provider)
      site_settings.setting(:my_setting, "yaml_default")

      register_override_provider { { my_setting: "for_#{site_a_provider.current_site}" } }

      site_settings.refresh!
      expect(site_settings.defaults.get(:my_setting)).to eq("for_site_a")

      site_a_provider.current_site = "site_b"
      site_settings.refresh!
      expect(site_settings.defaults.get(:my_setting)).to eq("for_site_b")

      site_a_provider.current_site = "site_a"
      expect(site_settings.defaults.get(:my_setting)).to eq("for_site_a")
    end

    it "applies active upcoming change default overrides after plugin default overrides" do
      settings.setting(:suggested_topics_max_days_old, 365)
      settings.instance_variable_set(
        :@upcoming_change_default_overrides,
        {
          suggested_topics_max_days_old: {
            new_default: 1000,
            upcoming_change: :increase_suggested_topics_max_days_old_default,
          },
        },
      )

      register_override_provider { { suggested_topics_max_days_old: 90 } }

      UpcomingChanges
        .stubs(:enabled?)
        .with(:increase_suggested_topics_max_days_old_default)
        .returns(false)
      settings.refresh!
      expect(settings.suggested_topics_max_days_old).to eq(90)
      expect(settings.defaults.get(:suggested_topics_max_days_old)).to eq(90)

      UpcomingChanges
        .stubs(:enabled?)
        .with(:increase_suggested_topics_max_days_old_default)
        .returns(true)
      settings.refresh!
      expect(settings.suggested_topics_max_days_old).to eq(1000)
      expect(settings.defaults.get(:suggested_topics_max_days_old)).to eq(1000)
      expect(
        settings.defaults.upcoming_change_override_metadata(:suggested_topics_max_days_old),
      ).to eq(
        old_default: "90",
        new_default: "1000",
        change_setting_name: :increase_suggested_topics_max_days_old_default,
      )
      expect(
        settings.defaults.all(include_upcoming_changes_overrides: false)[
          :suggested_topics_max_days_old
        ],
      ).to eq(90)
    end

    it "isolates active upcoming change overrides per site when plugin overrides are present" do
      site_provider = TestLocalProcessProvider.new
      site_provider.current_site = "site_a"
      site_settings = new_settings(site_provider)
      site_settings.setting(:suggested_topics_max_days_old, 365)
      site_settings.instance_variable_set(
        :@upcoming_change_default_overrides,
        {
          suggested_topics_max_days_old: {
            new_default: 1000,
            upcoming_change: :increase_suggested_topics_max_days_old_default,
          },
        },
      )

      register_override_provider { { suggested_topics_max_days_old: 90 } }

      UpcomingChanges
        .stubs(:enabled?)
        .with(:increase_suggested_topics_max_days_old_default)
        .returns(false)
      site_settings.refresh!
      expect(site_settings.defaults.get(:suggested_topics_max_days_old)).to eq(90)

      site_provider.current_site = "site_b"
      UpcomingChanges
        .stubs(:enabled?)
        .with(:increase_suggested_topics_max_days_old_default)
        .returns(true)
      site_settings.refresh!
      expect(site_settings.defaults.get(:suggested_topics_max_days_old)).to eq(1000)

      site_provider.current_site = "site_a"
      expect(site_settings.defaults.get(:suggested_topics_max_days_old)).to eq(90)
    end
  end

  describe "#get" do
    it "preserves false and nil locale defaults and falls back to English" do
      settings.defaults.load_setting("bool_default", true, zh_CN: false)
      settings.defaults.load_setting("nil_locale", "en_val", zh_CN: nil)

      expect(settings.defaults.get(:bool_default)).to eq(true)
      expect(settings.defaults.get("bool_default", "zh_CN")).to eq(false)
      expect(settings.defaults.get(:nil_locale, "zh_CN")).to eq(nil)
      expect(settings.defaults.get(:bool_default, nil)).to eq(true)
      expect(settings.defaults.get(:bool_default, "fr")).to eq(true)
    end
  end

  describe "upcoming change default overrides" do
    before do
      settings.setting(:suggested_topics_max_days_old, 365)
      settings.instance_variable_set(
        :@upcoming_change_default_overrides,
        {
          suggested_topics_max_days_old: {
            new_default: 1000,
            upcoming_change: :increase_suggested_topics_max_days_old_default,
          },
        },
      )
    end

    describe ".all" do
      context "when the upcoming change override is active" do
        before do
          settings.defaults.activate_upcoming_change_override(
            :increase_suggested_topics_max_days_old_default,
          )
        end

        it "uses upcoming change default overrides by default" do
          expect(settings.defaults.all[:suggested_topics_max_days_old]).to eq(1000)
        end

        context "when include_upcoming_changes_overrides is false" do
          it "does not use upcoming change default overrides" do
            expect(
              settings.defaults.all(include_upcoming_changes_overrides: false)[
                :suggested_topics_max_days_old
              ],
            ).to eq(365)
          end
        end
      end

      context "when the upcoming change override is not active" do
        before do
          settings.defaults.deactivate_upcoming_change_override(
            :increase_suggested_topics_max_days_old_default,
          )
        end

        it "does not use upcoming change default overrides" do
          expect(settings.defaults.all[:suggested_topics_max_days_old]).to eq(365)
        end
      end
    end

    describe ".get" do
      context "when the upcoming change override is active" do
        before do
          settings.defaults.activate_upcoming_change_override(
            :increase_suggested_topics_max_days_old_default,
          )
        end

        it "returns the upcoming change default override" do
          expect(settings.defaults.get(:suggested_topics_max_days_old)).to eq(1000)
        end
      end

      context "when the upcoming change override is not active" do
        before do
          settings.defaults.deactivate_upcoming_change_override(
            :increase_suggested_topics_max_days_old_default,
          )
        end

        it "returns the original default" do
          expect(settings.defaults.get(:suggested_topics_max_days_old)).to eq(365)
        end
      end
    end

    describe ".upcoming_change_override_metadata" do
      before do
        settings.defaults.activate_upcoming_change_override(
          :increase_suggested_topics_max_days_old_default,
        )
      end

      it "returns the upcoming change override metadata" do
        expect(
          settings.defaults.upcoming_change_override_metadata(:suggested_topics_max_days_old),
        ).to eq(
          old_default: "365",
          new_default: "1000",
          change_setting_name: :increase_suggested_topics_max_days_old_default,
        )
      end

      context "when the upcoming change override is not active" do
        before do
          settings.defaults.deactivate_upcoming_change_override(
            :increase_suggested_topics_max_days_old_default,
          )
        end

        it "returns nil" do
          expect(
            settings.defaults.upcoming_change_override_metadata(:suggested_topics_max_days_old),
          ).to be_nil
        end
      end
    end
  end
end
