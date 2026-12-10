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
      settings.setting(:other_setting, "otherval", locale_default: { zh_CN: "cn_other" })
      settings.setting(:bool_setting, true)
      settings.setting(:nullable_setting, "present")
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

    it "can change defaults with :site_setting_defaults" do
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

    it "can change defaults with register_site_setting_default_overrides without duplicating all defaults" do
      overrides = {
        my_setting: "overridden default",
        bool_setting: false,
        nullable_setting: nil,
      }.freeze

      register_override_provider { overrides }

      Hash.any_instance.expects(:dup).never
      Hash.any_instance.expects(:merge).never

      expect(settings.defaults.get(:my_setting)).to eq("overridden default")
      expect(settings.defaults.get("my_setting")).to eq("overridden default")
      expect(settings.defaults.get(:my_setting, :zh_CN)).to eq("overridden default")
      expect(settings.defaults.get(:bool_setting)).to eq(false)
      expect(settings.defaults.get(:nullable_setting)).to eq(nil)
      expect(settings.defaults.get(:other_setting)).to eq("otherval")
      expect(settings.defaults.get(:other_setting, :zh_CN)).to eq("cn_other")

      Hash.any_instance.unstub(:dup)
      Hash.any_instance.unstub(:merge)

      expect(settings.defaults.all[:my_setting]).to eq("overridden default")
      expect(settings.defaults.all[:bool_setting]).to eq(false)
      expect(settings.defaults.all[:nullable_setting]).to eq(nil)
      expect(settings.defaults.all[:other_setting]).to eq("otherval")
      expect(settings.defaults.all("zh_CN")[:other_setting]).to eq("cn_other")
    end

    it "composes multiple register_site_setting_default_overrides providers in registration order" do
      first_overrides = { my_setting: "first", other_setting: "from_first" }.freeze
      second_overrides = { my_setting: "second", bool_setting: false }.freeze

      register_override_provider { first_overrides }
      register_override_provider { nil }
      register_override_provider { second_overrides }

      expect(settings.defaults.get(:my_setting)).to eq("second")
      expect(settings.defaults.get(:other_setting)).to eq("from_first")
      expect(settings.defaults.get(:bool_setting)).to eq(false)

      all_defaults = settings.defaults.all
      expect(all_defaults[:my_setting]).to eq("second")
      expect(all_defaults[:other_setting]).to eq("from_first")
      expect(all_defaults[:bool_setting]).to eq(false)
    end

    it "applies register_site_setting_default_overrides over active upcoming change overrides" do
      settings.setting(:my_upcoming_change, false)
      settings.instance_variable_set(
        :@upcoming_change_default_overrides,
        {
          my_setting: {
            new_default: "upcoming_default",
            upcoming_change: :my_upcoming_change,
          },
          other_setting: {
            new_default: "other_upcoming_default",
            upcoming_change: :my_upcoming_change,
          },
        },
      )

      overrides = { my_setting: "plugin_default" }.freeze
      register_override_provider { overrides }

      UpcomingChanges.stubs(:enabled?).with(:my_upcoming_change).returns(true)
      settings.refresh!

      expect(settings.defaults.get(:my_setting)).to eq("plugin_default")
      expect(settings.defaults.get(:other_setting)).to eq("other_upcoming_default")
      expect(settings.defaults.all[:my_setting]).to eq("plugin_default")
      expect(settings.defaults.all[:other_setting]).to eq("other_upcoming_default")
      expect(settings.my_setting).to eq("plugin_default")
      expect(settings.other_setting).to eq("other_upcoming_default")

      UpcomingChanges.stubs(:exists?).returns(false)
      UpcomingChanges.stubs(:exists?).with(:my_upcoming_change).returns(true)
      settings.my_upcoming_change = true
      expect(settings.my_setting).to eq("plugin_default")
    end

    it "composes register_site_setting_default_overrides before :site_setting_defaults" do
      overrides = { my_setting: "from_overrides", other_setting: "other_from_overrides" }.freeze
      register_override_provider { overrides }

      block =
        proc { |defaults| defaults.merge(my_setting: "#{defaults[:my_setting]}_and_defaults") }
      plugin_instance.register_modifier(:site_setting_defaults, &block)
      registered_modifiers << [plugin_instance, :site_setting_defaults, block]

      expect(settings.defaults.get(:my_setting)).to eq("from_overrides_and_defaults")
      expect(settings.defaults.get(:other_setting)).to eq("other_from_overrides")
      expect(settings.defaults.all[:my_setting]).to eq("from_overrides_and_defaults")
      expect(settings.defaults.all[:other_setting]).to eq("other_from_overrides")
    end

    it "applies dependent upcoming change defaults during refresh! in a single pass" do
      settings.setting(:prereq_setting, false)
      settings.setting(:dependent_target, 10)
      settings.setting(:prereq_change, false)
      settings.setting(:dependent_change, false)
      settings.instance_variable_set(
        :@upcoming_change_default_overrides,
        {
          prereq_setting: {
            new_default: true,
            upcoming_change: :prereq_change,
          },
          dependent_target: {
            new_default: 20,
            upcoming_change: :dependent_change,
          },
        },
      )

      UpcomingChanges.stubs(:enabled?).with(:prereq_change).returns(true)
      UpcomingChanges
        .stubs(:enabled?)
        .with { |name| name == :dependent_change && !settings.prereq_setting }
        .returns(false)
      UpcomingChanges
        .stubs(:enabled?)
        .with { |name| name == :dependent_change && settings.prereq_setting }
        .returns(true)

      settings.refresh!

      expect(settings.prereq_setting).to eq(true)
      expect(settings.dependent_target).to eq(20)
    end

    it "reconciles dependent upcoming changes when a legacy :site_setting_defaults modifier changes a prerequisite" do
      settings.setting(:prereq_setting, false)
      settings.setting(:dependent_target, 10)
      settings.setting(:other_target, 50)
      settings.setting(:prereq_change, false)
      settings.setting(:dependent_change, false)
      settings.setting(:other_change, false)
      settings.instance_variable_set(
        :@upcoming_change_default_overrides,
        {
          prereq_setting: {
            new_default: true,
            upcoming_change: :prereq_change,
          },
          dependent_target: {
            new_default: 20,
            upcoming_change: :dependent_change,
          },
          other_target: {
            new_default: 100,
            upcoming_change: :other_change,
          },
        },
      )

      block =
        proc do |defaults|
          defaults[:other_target] == 100 ? defaults.merge(prereq_setting: false) : defaults
        end
      plugin_instance.register_modifier(:site_setting_defaults, &block)
      registered_modifiers << [plugin_instance, :site_setting_defaults, block]

      UpcomingChanges.stubs(:enabled?).with(:prereq_change).returns(true)
      UpcomingChanges.stubs(:enabled?).with(:other_change).returns(true)
      UpcomingChanges
        .stubs(:enabled?)
        .with { |name| name == :dependent_change && !settings.prereq_setting }
        .returns(false)
      UpcomingChanges
        .stubs(:enabled?)
        .with { |name| name == :dependent_change && settings.prereq_setting }
        .returns(true)

      settings.refresh!

      expect(settings.prereq_setting).to eq(false)
      expect(settings.other_target).to eq(100)
      expect(settings.dependent_target).to eq(10)
      expect(settings.defaults.get(:dependent_target)).to eq(10)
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
