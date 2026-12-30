# frozen_string_literal: true

RSpec.describe Plugin::Instance do
  subject(:plugin_instance) { described_class.new(metadata) }

  let(:metadata) { Plugin::Metadata.parse <<TEXT }
# name: discourse-sample-plugin
# about: about: my plugin
# version: 0.1
# authors: Frank Zappa
# contact emails: frankz@example.com
# url: http://discourse.org
# required version: 1.3.0beta6+48
# meta_topic_id: 1234
# label: experimental

some_ruby
TEXT

  around { |example| allow_missing_translations(&example) }

  after do |example|
    DiscoursePluginRegistry.reset! unless example.metadata[:isolated_stat_registry]
  end

  describe "#register_first_admin_bootstrap" do
    it "filters callbacks by whether their plugin is currently enabled" do
      plugin_instance.enabled_site_setting(:discourse_sample_plugin_enabled)
      callback = ->(user) { user }
      plugin_instance.register_first_admin_bootstrap(&callback)

      SiteSetting.discourse_sample_plugin_enabled = true
      expect(DiscoursePluginRegistry.first_admin_bootstrap).to contain_exactly(callback)

      SiteSetting.discourse_sample_plugin_enabled = false
      expect(DiscoursePluginRegistry.first_admin_bootstrap).to be_empty

      SiteSetting.discourse_sample_plugin_enabled = true
      expect(DiscoursePluginRegistry.first_admin_bootstrap).to contain_exactly(callback)
    end
  end

  describe "#register_preloaded_data" do
    it "namespaces keys and filters disabled plugins at lookup time" do
      plugin_instance.enabled_site_setting(:discourse_sample_plugin_enabled)
      plugin_instance.register_preloaded_data("visibility") { |guardian| guardian.authenticated? }

      SiteSetting.discourse_sample_plugin_enabled = true
      expect(DiscoursePluginRegistry.preloaded_data_callbacks.pluck(:key)).to eq(
        ["discourse-sample-plugin:visibility"],
      )

      SiteSetting.discourse_sample_plugin_enabled = false
      expect(DiscoursePluginRegistry.preloaded_data_callbacks).to eq([])
    end

    it "requires a block" do
      expect { plugin_instance.register_preloaded_data("visibility") }.to raise_error(
        ArgumentError,
        "register_preloaded_data requires a block",
      )
    end
  end

  describe "#register_navigation_destination" do
    it "namespaces destinations and filters disabled plugins at lookup time" do
      plugin_instance.enabled_site_setting(:discourse_sample_plugin_enabled)
      plugin_instance.register_navigation_destination(
        "example",
        path: "/admin/example",
        title: "example.title",
        description: "example.description",
      ) { |guardian| guardian.is_admin? }

      SiteSetting.discourse_sample_plugin_enabled = true
      expect(DiscoursePluginRegistry.navigation_destinations.map(&:id)).to eq(
        ["discourse-sample-plugin:example"],
      )

      SiteSetting.discourse_sample_plugin_enabled = false
      expect(DiscoursePluginRegistry.navigation_destinations).to eq([])
    end
  end

  # NOTE: sample_plugin_site_settings.yml is always loaded in tests in site_setting.rb

  describe ".humanized_name" do
    before do
      TranslationOverride.upsert!(
        "en",
        "admin_js.admin.site_settings.categories.discourse_sample_plugin",
        "Sample Plugin Category Name",
      )
    end

    it "defaults to using the plugin name with the discourse- prefix removed" do
      expect(plugin_instance.humanized_name).to eq("Sample plugin")
    end

    it "uses the plugin setting category name if it exists" do
      plugin_instance.enabled_site_setting(:discourse_sample_plugin_enabled)
      expect(plugin_instance.humanized_name).to eq("Sample Plugin Category Name")
    end

    it "the plugin name the plugin site settings are still under the generic plugins: category" do
      plugin_instance.stubs(:setting_category).returns("plugins")
      expect(plugin_instance.humanized_name).to eq("Sample plugin")
    end

    it "converts underscores in the plugin name to spaces" do
      plugin_instance.metadata.stubs(:name).returns("docker_manager")
      expect(plugin_instance.humanized_name).to eq("Docker manager")
    end

    it "removes any Discourse prefix from the setting category name" do
      TranslationOverride.upsert!(
        "en",
        "admin_js.admin.site_settings.categories.discourse_sample_plugin",
        "Discourse Sample Plugin Category Name",
      )
      plugin_instance.enabled_site_setting(:discourse_sample_plugin_enabled)
      expect(plugin_instance.humanized_name).to eq("Sample Plugin Category Name")
    end
  end

  describe "find_all" do
    it "can find plugins correctly" do
      plugins = Plugin::Instance.find_all("#{Rails.root.join("spec/fixtures/plugins")}")
      expect(plugins.count).to eq(6)
      plugin = plugins[3]

      expect(plugin.name).to eq("plugin-name")
      expect(plugin.path).to eq("#{Rails.root.join("spec/fixtures/plugins/my_plugin/plugin.rb")}")

      plugin.git_repo.stubs(:latest_local_commit).returns("123456")
      plugin.git_repo.stubs(:url).returns("http://github.com/discourse/discourse-plugin")

      expect(plugin.commit_hash).to eq("123456")
      expect(plugin.commit_url).to eq("http://github.com/discourse/discourse-plugin/commit/123456")
      expect(plugin.discourse_owned?).to eq(true)
    end

    it "does not blow up on missing directory" do
      plugins = Plugin::Instance.find_all("#{Rails.root.join("frank_zappa")}")
      expect(plugins.count).to eq(0)
    end
  end

  describe "stats" do
    after { DiscoursePluginRegistry.reset! }

    it "returns core stats" do
      stats = Plugin::Instance.stats
      expect(stats.keys).to contain_exactly(
        :topics_last_day,
        :topics_7_days,
        :topics_30_days,
        :topics_count,
        :posts_last_day,
        :posts_7_days,
        :posts_30_days,
        :posts_count,
        :users_last_day,
        :users_7_days,
        :users_30_days,
        :users_count,
        :active_users_last_day,
        :active_users_7_days,
        :active_users_30_days,
        :likes_last_day,
        :likes_7_days,
        :likes_30_days,
        :likes_count,
        :participating_users_last_day,
        :participating_users_7_days,
        :participating_users_30_days,
        # grouped under their stat type rather than being flat top-level keys
        :onboarding,
        :category_types,
        :mcp,
      )
    end

    it "returns stats registered by plugins" do
      plugin = Plugin::Instance.new
      stats_name = "plugin_stats"
      plugin.register_stat(stats_name) do
        { :last_day => 1, "7_days" => 10, "30_days" => 100, :count => 1000 }
      end

      stats = Plugin::Instance.stats

      expect(stats.with_indifferent_access).to match(
        hash_including(
          "#{stats_name}_last_day": 1,
          "#{stats_name}_7_days": 10,
          "#{stats_name}_30_days": 100,
          "#{stats_name}_count": 1000,
        ),
      )
    end
  end

  describe "git repo details" do
    describe ".discourse_owned?" do
      it "returns true if the plugin is on github in discourse-org or discourse orgs" do
        plugin = Plugin::Instance.find_all("#{Rails.root.join("spec/fixtures/plugins")}")[3]
        plugin.git_repo.stubs(:latest_local_commit).returns("123456")
        plugin.git_repo.stubs(:url).returns("http://github.com/discourse/discourse-plugin")
        expect(plugin.discourse_owned?).to eq(true)

        plugin.git_repo.stubs(:url).returns("http://github.com/discourse-org/discourse-plugin")
        expect(plugin.discourse_owned?).to eq(true)

        plugin.git_repo.stubs(:url).returns("http://github.com/someguy/someguy-plugin")
        expect(plugin.discourse_owned?).to eq(false)
      end

      it "returns false if the commit_url is missing because of git command issues" do
        plugin = Plugin::Instance.find_all("#{Rails.root.join("spec/fixtures/plugins")}")[3]
        plugin.git_repo.stubs(:latest_local_commit).returns(nil)
        expect(plugin.discourse_owned?).to eq(false)
      end

      it "returns false if the commit_url has a nil path" do
        plugin = Plugin::Instance.find_all("#{Rails.root.join("spec/fixtures/plugins")}")[3]
        plugin.git_repo.stubs(:latest_local_commit).returns("123456")
        plugin.git_repo.stubs(:url).returns("invalid://url")
        parsed_url = URI.parse("invalid://url")
        parsed_url.stubs(:path).returns(nil)
        UrlHelper.stubs(:relaxed_parse).returns(parsed_url)
        expect(plugin.discourse_owned?).to eq(false)
      end
    end

    describe ".preinstalled?" do
      it "returns true when the plugin directory has no .git directory" do
        plugin = Plugin::Instance.find_all("#{Rails.root.join("spec/fixtures/plugins")}")[3]
        expect(plugin.preinstalled?).to eq(true)
      end

      it "returns false when the plugin directory has a .git directory" do
        Dir.mktmpdir do |tmpdir|
          FileUtils.mkdir_p(File.join(tmpdir, ".git"))
          File.write(File.join(tmpdir, "plugin.rb"), "# name: test-plugin\n# about: test")
          plugin = Plugin::Instance.new(nil, File.join(tmpdir, "plugin.rb"))
          expect(plugin.preinstalled?).to eq(false)
        end
      end
    end
  end

  describe "enabling/disabling" do
    it "is enabled by default" do
      expect(Plugin::Instance.new.enabled?).to eq(true)
    end

    context "with a plugin that extends things" do
      class Trout
        attr_accessor :data
      end

      class TroutSerializer < ApplicationSerializer
        attribute :name

        def name
          "a trout"
        end
      end

      class TroutJuniorSerializer < TroutSerializer
        attribute :i_am_child

        def name
          "a trout jr"
        end

        def i_am_child
          true
        end
      end

      class TroutPlugin < Plugin::Instance
        attr_accessor :enabled

        def enabled?
          @enabled
        end
      end

      before do
        @plugin = TroutPlugin.new
        @trout = Trout.new

        poison = TroutSerializer.new(@trout)
        poison.attributes

        poison = TroutJuniorSerializer.new(@trout)
        poison.attributes

        # New method
        @plugin.add_to_class(:trout, :status?) { "evil" }

        # DiscourseEvent
        @hello_count = 0
        @increase_count = -> { @hello_count += 1 }
        @set = @plugin.on(:hello, &@increase_count)

        # Serializer
        @plugin.add_to_serializer(:trout, :scales) { 1024 }
        @plugin.add_to_serializer(:trout, :unconditional_scales, respect_plugin_enabled: false) do
          2048
        end
        @plugin.add_to_serializer(
          :trout,
          :conditional_scales,
          include_condition: -> { !!object.data&.[](:has_scales) },
        ) { 4096 }

        @serializer = TroutSerializer.new(@trout)
        @child_serializer = TroutJuniorSerializer.new(@trout)
      end

      after { DiscourseEvent.off(:hello, &@set.first) }

      it "checks enabled/disabled functionality for extensions" do
        # with an enabled plugin
        @plugin.enabled = true
        expect(@trout.status?).to eq("evil")
        DiscourseEvent.trigger(:hello)
        expect(@hello_count).to eq(1)
        expect(@serializer.scales).to eq(1024)
        expect(@serializer.include_scales?).to eq(true)

        expect(@child_serializer.attributes[:scales]).to eq(1024)

        # When a plugin is disabled
        @plugin.enabled = false
        expect(@trout.status?).to eq(nil)
        DiscourseEvent.trigger(:hello)
        expect(@hello_count).to eq(1)
        expect(@serializer.scales).to eq(1024)
        expect(@serializer.include_scales?).to eq(false)
        expect(@serializer.include_unconditional_scales?).to eq(true)
        expect(@serializer.name).to eq("a trout")

        expect(@child_serializer.scales).to eq(1024)
        expect(@child_serializer.include_scales?).to eq(false)
        expect(@child_serializer.name).to eq("a trout jr")
      end

      it "can control the include_* implementation" do
        @plugin.enabled = true

        expect(@serializer.scales).to eq(1024)
        expect(@serializer.include_scales?).to eq(true)

        expect(@serializer.unconditional_scales).to eq(2048)
        expect(@serializer.include_unconditional_scales?).to eq(true)

        expect(@serializer.include_conditional_scales?).to eq(false)
        @trout.data = { has_scales: true }
        expect(@serializer.include_conditional_scales?).to eq(true)

        @plugin.enabled = false
        expect(@serializer.include_scales?).to eq(false)
        expect(@serializer.include_unconditional_scales?).to eq(true)
        expect(@serializer.include_conditional_scales?).to eq(false)
      end

      it "only returns HTML if enabled" do
        ctx = Trout.new
        ctx.data = "hello"

        @plugin.register_html_builder("test:html") { |c| "<div>#{c.data}</div>" }
        @plugin.enabled = false
        expect(DiscoursePluginRegistry.build_html("test:html", ctx)).to eq("")
        @plugin.enabled = true
        expect(DiscoursePluginRegistry.build_html("test:html", ctx)).to eq("<div>hello</div>")
      end

      it "can act when the plugin is enabled/disabled" do
        plugin = Plugin::Instance.new
        plugin.enabled_site_setting(:discourse_sample_plugin_enabled)

        SiteSetting.discourse_sample_plugin_enabled = false
        expect(plugin.enabled?).to eq(false)

        begin
          expected_old_value = expected_new_value = nil

          event_handler =
            plugin.on_enabled_change do |old_value, new_value|
              expected_old_value = old_value
              expected_new_value = new_value
            end

          SiteSetting.discourse_sample_plugin_enabled = true
          expect(expected_old_value).to eq(false)
          expect(expected_new_value).to eq(true)

          SiteSetting.discourse_sample_plugin_enabled = false
          expect(expected_old_value).to eq(true)
          expect(expected_new_value).to eq(false)

          # ensures only the setting specified in `enabled_site_setting` is tracked
          expected_old_value = expected_new_value = nil
          plugin.enabled_site_setting(:discourse_sample_plugin_enabled_alternative)
          SiteSetting.discourse_sample_plugin_enabled = true
          expect(expected_old_value).to be_nil
          expect(expected_new_value).to be_nil
        ensure
          # clear the underlying DiscourseEvent
          DiscourseEvent.off(:site_setting_changed, &event_handler)
        end
      end
    end
  end

  describe "register asset" do
    it "populates the DiscoursePluginRegistry" do
      plugin = Plugin::Instance.new nil, "/tmp/test.rb"
      plugin.register_asset("test.css")
      plugin.register_asset("test2.css")

      plugin.send :register_assets!

      expect(DiscoursePluginRegistry.mobile_stylesheets[plugin.directory_name]).to be_nil
      expect(DiscoursePluginRegistry.stylesheets[plugin.directory_name].count).to eq(2)
    end

    it "remaps vendored_core_pretty_text asset" do
      plugin = Plugin::Instance.new nil, "/tmp/test.rb"
      plugin.register_asset("moment.js", :vendored_core_pretty_text)

      plugin.send :register_assets!

      expect(DiscoursePluginRegistry.vendored_core_pretty_text.first).to eq(
        "#{Rails.root.join("vendor/runtime_node_modules/moment/moment.js")}",
      )
    end
  end

  describe "register service worker" do
    it "populates the DiscoursePluginRegistry" do
      plugin = Plugin::Instance.new nil, "/tmp/test.rb"
      plugin.register_service_worker("test.js")
      plugin.register_service_worker("test2.js")

      plugin.send :register_service_workers!

      expect(DiscoursePluginRegistry.service_workers.count).to eq(2)
    end
  end

  describe "#add_report" do
    after { Report.remove_report("readers") }

    it "adds a report with admin-only related items" do
      plugin = Plugin::Instance.new nil, "/tmp/test.rb"
      plugin.add_report("readers", admin_only_related_items: true) {}

      expect(Report.respond_to?(:report_readers)).to eq(true)
      expect(Report.admin_only_related_items_report_types).to include("readers")
    end

    it "adds an admin-only report" do
      plugin = Plugin::Instance.new nil, "/tmp/test.rb"
      plugin.add_report("readers", admin_only: true) {}

      expect(Report.admin_only_report_types).to include("readers")
      expect(Report.hidden?("readers", guardian: Fabricate(:moderator).guardian)).to eq(true)
      expect(Report.hidden?("readers", guardian: Fabricate(:admin).guardian)).to eq(false)
    end
  end

  describe "#activate!" do
    before do
      # lets piggy back on another boolean setting, so we don't dirty our SiteSetting object
      SiteSetting.enable_badges = false
    end

    it "can activate plugins correctly" do
      plugin = plugin_from_fixtures("my_plugin")
      junk_file = "#{plugin.auto_generated_path}/junk"

      plugin.ensure_directory(junk_file)
      File.open("#{plugin.auto_generated_path}/junk", "w") { |f| f.write("junk") }
      plugin.activate!

      # calls ensure_assets! make sure they are there
      expect(plugin.assets.count).to eq(1)
      plugin.assets.each { |a, opts| expect(File.exist?(a)).to eq(true) }

      # ensure it cleans up all crap in autogenerated directory
      expect(File.exist?(junk_file)).to eq(false)
    end

    it "registers auth providers correctly" do
      plugin = plugin_from_fixtures("my_plugin")
      plugin.activate!
      expect(DiscoursePluginRegistry.auth_providers.count).to eq(0)
      plugin.notify_after_initialize
      expect(DiscoursePluginRegistry.auth_providers.count).to eq(1)
      auth_provider = DiscoursePluginRegistry.auth_providers.to_a[0]
      expect(auth_provider.authenticator.name).to eq("facebook")
    end

    it "finds all the custom assets" do
      plugin = plugin_from_fixtures("my_plugin")

      plugin.register_asset("test.css")
      plugin.register_asset("test2.scss")
      plugin.register_asset("mobile.css", :mobile)
      plugin.register_asset("desktop.css", :desktop)
      plugin.register_asset("desktop2.css", :desktop)
      plugin.register_asset("admin.css", :admin)

      plugin.activate!

      expect(DiscoursePluginRegistry.javascripts.count).to eq(1)
      expect(DiscoursePluginRegistry.desktop_stylesheets[plugin.directory_name].count).to eq(2)
      expect(DiscoursePluginRegistry.stylesheets[plugin.directory_name].count).to eq(2)
      expect(DiscoursePluginRegistry.mobile_stylesheets[plugin.directory_name].count).to eq(1)
      expect(DiscoursePluginRegistry.admin_stylesheets[plugin.directory_name].count).to eq(1)
    end
  end

  describe "#notify_after_initialize" do
    let(:plugin) { Plugin::Instance.new(nil, "/tmp/test.rb") }

    it "tolerates initializers using an enum whose column has not been migrated yet" do
      model =
        Class.new(ActiveRecord::Base) do
          self.table_name = "categories"
          enum :not_migrated_yet, { a: 0, b: 1 }
        end
      ran_next_initializer = false
      plugin.after_initialize { model.first }
      plugin.after_initialize { ran_next_initializer = true }

      expect { plugin.notify_after_initialize }.not_to raise_error
      expect(ran_next_initializer).to eq(true)
    end

    it "tolerates initializers querying a table that has not been migrated yet" do
      plugin.after_initialize do
        ActiveRecord::Base.connection.execute("SELECT 1 FROM not_migrated_yet_table")
      end

      expect { plugin.notify_after_initialize }.not_to raise_error
    end

    it "re-raises unrelated errors" do
      plugin.after_initialize { raise "boom" }

      expect { plugin.notify_after_initialize }.to raise_error(RuntimeError, "boom")
    end
  end

  describe "serialized_current_user_fields" do
    before { DiscoursePluginRegistry.serialized_current_user_fields << "has_car" }

    after { DiscoursePluginRegistry.serialized_current_user_fields.delete "has_car" }

    it "correctly serializes custom user fields" do
      DiscoursePluginRegistry.serialized_current_user_fields << "has_car"
      user = Fabricate(:user)
      user.custom_fields["has_car"] = "true"
      user.custom_fields["has_bike"] = "true"
      user.save!

      payload = JSON.parse(CurrentUserSerializer.new(user, scope: Guardian.new(user)).to_json)
      expect(payload["current_user"]["custom_fields"]["has_car"]).to eq("true")
      expect(payload["current_user"]["custom_fields"]).not_to have_key("has_bike")

      payload = JSON.parse(UserSerializer.new(user, scope: Guardian.new(user)).to_json)
      expect(payload["user"]["custom_fields"]["has_car"]).to eq("true")

      UserCustomField.destroy_all
      user.reload

      payload = JSON.parse(CurrentUserSerializer.new(user, scope: Guardian.new(user)).to_json)
      expect(payload["current_user"]["custom_fields"]).to eq({})

      payload = JSON.parse(UserSerializer.new(user, scope: Guardian.new(user)).to_json)
      expect(payload["user"]["custom_fields"]).to eq({})
    end
  end

  describe ".register_seedfu_fixtures" do
    it "adds the new path to SeedFu's fixture paths" do
      plugin = Plugin::Instance.new nil, "/tmp/test.rb"
      plugin.register_seedfu_fixtures(["some_path"])
      plugin.register_seedfu_fixtures("some_path2")

      expect(SeedFu.fixture_paths).to include("some_path")
      expect(SeedFu.fixture_paths).to include("some_path2")
    end
  end

  describe "#gem" do
    let(:plugin_instance) { described_class.new(metadata, "/tmp/sample/plugin.rb") }

    it "refuses to be mixed with a Gemfile" do
      metadata.gemfile = "true"

      expect { plugin_instance.gem("some_gem", "1.0.0") }.to raise_error(
        RuntimeError,
        "Plugin sample declares its gems in a Gemfile, `gem` can't be mixed with that",
      )
    end
  end

  describe "#add_model_callback" do
    let(:metadata) do
      metadata = Plugin::Metadata.new
      metadata.name = "test"
      metadata
    end

    let(:plugin_instance) do
      plugin = Plugin::Instance.new(nil, "/tmp/test.rb")
      plugin.metadata = metadata
      plugin
    end

    it "adds the expected callback" do
      called = 0

      plugin_instance.add_model_callback(User, :after_create) { called += 1 }

      user = Fabricate(:user)

      expect(called).to eq(1)

      user.update!(username: "some_username")

      expect(called).to eq(1)
    end

    it "adds the expected callback with options" do
      called = 0

      plugin_instance.add_model_callback(User, :after_commit, on: :create) { called += 1 }

      user = Fabricate(:user)

      expect(called).to eq(1)

      user.update!(username: "some_username")

      expect(called).to eq(1)
    end
  end

  describe "locales" do
    let!(:plugin) { plugin_from_fixtures("custom_locales") }
    let(:plugin_path) { File.dirname(plugin.path) }
    let(:plural) do
      {
        keys: %i[one few other],
        rule:
          lambda do |n|
            return :one if n == 1
            return :few if n < 10
            :other
          end,
      }
    end

    def register_locale(locale, opts)
      plugin.register_locale(locale, opts)
      plugin.activate!

      DiscoursePluginRegistry.locales[locale]
    end

    it "enables the registered locales only on activate" do
      plugin.register_locale("foo_BAR", name: "Foo", nativeName: "Foo Bar", plural: plural)
      plugin.register_locale("tup", name: "Tupi", nativeName: "Tupi", fallbackLocale: "pt_BR")
      expect(DiscoursePluginRegistry.locales.count).to eq(0)

      plugin.activate!

      expect(DiscoursePluginRegistry.locales.count).to eq(2)
    end

    it "allows finding the locale by string and symbol" do
      register_locale("foo_BAR", name: "Foo", nativeName: "Foo Bar", plural: plural)

      expect(DiscoursePluginRegistry.locales).to have_key(:foo_BAR)
      expect(DiscoursePluginRegistry.locales).to have_key("foo_BAR")
    end

    it "correctly registers a new locale" do
      locale = register_locale("foo_BAR", name: "Foo", nativeName: "Foo Bar", plural: plural)

      expect(DiscoursePluginRegistry.locales.count).to eq(1)
      expect(DiscoursePluginRegistry.locales).to have_key(:foo_BAR)

      expect(locale[:fallbackLocale]).to be_nil
      expect(locale[:moment_js]).to eq(
        ["foo_BAR", "#{plugin_path}/lib/javascripts/locale/moment_js/foo_BAR.js"],
      )
      expect(locale[:moment_js_timezones]).to eq(
        ["foo_BAR", "#{plugin_path}/lib/javascripts/locale/moment_js_timezones/foo_BAR.js"],
      )
      expect(locale[:plural]).to eq(plural.with_indifferent_access)

      expect(JsLocaleHelper.find_moment_locale(["foo_BAR"])).to eq(locale[:moment_js])
      expect(JsLocaleHelper.find_moment_locale(["foo_BAR"], timezone_names: true)).to eq(
        locale[:moment_js_timezones],
      )
    end

    it "correctly registers a new locale using a fallback locale" do
      locale = register_locale("tup", name: "Tupi", nativeName: "Tupi", fallbackLocale: "pt_BR")

      expect(DiscoursePluginRegistry.locales.count).to eq(1)
      expect(DiscoursePluginRegistry.locales).to have_key(:tup)

      expect(locale[:fallbackLocale]).to eq("pt_BR")
      expect(locale[:moment_js]).to eq(
        ["pt-br", "#{Rails.root.join("vendor/runtime_node_modules/moment/locale/pt-br.js")}"],
      )
      expect(locale[:moment_js_timezones]).to eq(
        [
          "pt",
          "#{Rails.root.join("vendor/runtime_node_modules/moment-timezone-names/locales/pt.js")}",
        ],
      )
      expect(locale[:plural]).to be_nil

      expect(JsLocaleHelper.find_moment_locale(["tup"])).to eq(locale[:moment_js])
    end

    it "correctly registers a new locale when some files exist in core" do
      locale = register_locale("tlh", name: "Klingon", nativeName: "tlhIngan Hol", plural: plural)

      expect(DiscoursePluginRegistry.locales.count).to eq(1)
      expect(DiscoursePluginRegistry.locales).to have_key(:tlh)

      expect(locale[:fallbackLocale]).to be_nil
      expect(locale[:moment_js]).to eq(
        ["tlh", "#{Rails.root.join("vendor/runtime_node_modules/moment/locale/tlh.js")}"],
      )
      expect(locale[:plural]).to eq(plural.with_indifferent_access)

      expect(JsLocaleHelper.find_moment_locale(["tlh"])).to eq(locale[:moment_js])
    end

    it "does not register a new locale when the fallback locale does not exist" do
      register_locale("bar", name: "Bar", nativeName: "Bar", fallbackLocale: "foo")
      expect(DiscoursePluginRegistry.locales.count).to eq(0)
    end

    shared_examples "rejecting an incomplete plugin locale" do |missing_path:|
      it "does not register the locale when a required file is missing" do
        path = "#{plugin_path}/#{missing_path}"
        File.stubs("exist?").returns(false)
        File.stubs("exist?").with(regexp_matches(/#{Regexp.quote(plugin_path)}.*/)).returns(true)
        File.stubs("exist?").with(path).returns(false)

        register_locale("foo_BAR", name: "Foo", nativeName: "Foo Bar", plural: plural)
        expect(DiscoursePluginRegistry.locales.count).to eq(0)
      end
    end

    context "without the client translations" do
      include_examples "rejecting an incomplete plugin locale",
                       missing_path: "config/locales/client.foo_BAR.yml"
    end

    context "without the server translations" do
      include_examples "rejecting an incomplete plugin locale",
                       missing_path: "config/locales/server.foo_BAR.yml"
    end

    context "without the Moment locale" do
      include_examples "rejecting an incomplete plugin locale",
                       missing_path: "lib/javascripts/locale/moment_js/foo_BAR.js"
    end
  end

  describe "#register_reviewable_type" do
    subject(:register_reviewable_type) { plugin_instance.register_reviewable_type(new_type) }

    context "when the provided class inherits from `Reviewable`" do
      let(:new_type) do
        class MyReviewable < Reviewable
        end
        MyReviewable
      end

      let(:new_scrubbable_type) do
        class MyScrubbableReviewable < Reviewable
          def scrub(reason, guardian)
            # scrub logic
          end
        end
        MyScrubbableReviewable
      end

      it "adds the provided class to the existing types" do
        expect { register_reviewable_type }.to change { Reviewable.types.size }.by(1)
        expect(Reviewable.types).to include(new_type)
      end

      it "shows the correct source for the new type" do
        register_reviewable_type
        expect(Reviewable.source_for(new_type)).to eq("discourse-sample-plugin")
      end

      it "isn't listed as a scrubbable type if it doesn't have a scrub method" do
        register_reviewable_type
        expect(Reviewable.scrubbable_types).not_to include(new_type)
      end

      it "is listed as a scrubbable type if it has a scrub method" do
        plugin_instance.register_reviewable_type(new_scrubbable_type)
        expect(Reviewable.scrubbable_types).to include(new_scrubbable_type)
      end

      context "when the plugin is disabled" do
        before do
          register_reviewable_type
          plugin_instance.stubs(:enabled?).returns(false)
        end

        it "does not return the new type" do
          expect(Reviewable.types).not_to be_blank
          expect(Reviewable.types).not_to include(new_type)
        end
      end
    end

    context "when the provided class does not inherit from `Reviewable`" do
      let(:new_type) { Class }

      it "does not add the provided class to the existing types" do
        expect { register_reviewable_type }.not_to change { Reviewable.types }
        expect(Reviewable.types).not_to be_blank
      end
    end
  end

  describe "#validate_cooked_post" do
    let(:plugin) { plugin_from_fixtures("my_plugin") }

    fab!(:post)

    after { DiscoursePluginRegistry.reset_register!(:cooked_post_validators) }

    it "gives every plugin the same document and keeps their errors" do
      docs = []
      plugin.validate_cooked_post { |_, doc| docs << doc }
      plugin.validate_cooked_post do |validated_post, doc|
        docs << doc
        validated_post.errors.add(:base, "No bold text") if doc.at_css("strong")
      end

      post.raw = "Some **bold** text"

      expect(post).not_to be_valid
      expect(post.errors[:base]).to contain_exactly("No bold text")
      expect(docs.size).to eq(2)
      expect(docs.first).to equal(docs.last)
    end

    it "skips posts whose raw is the same" do
      plugin.validate_cooked_post { |validated_post, _| validated_post.errors.add(:base, "No") }
      post.wiki = true

      expect(post).to be_valid
    end

    it "does not parse the HTML when no enabled plugin has a validator" do
      plugin.validate_cooked_post { |validated_post, _| validated_post.errors.add(:base, "No") }
      plugin.stubs(:enabled?).returns(false)
      PostAnalyzer.any_instance.expects(:doc_without_oneboxes).never
      post.raw = "Some new text"

      expect(post).to be_valid
    end
  end

  describe "#extend_list_method" do
    subject(:extend_list) do
      plugin_instance.extend_list_method(UserHistory, :staff_actions, %i[new_action another_action])
    end

    it "adds the provided values to the provided method on the provided class" do
      expect { extend_list }.to change { UserHistory.staff_actions.size }.by(2)
      expect(UserHistory.staff_actions).to include(:new_action, :another_action)
    end

    context "when the plugin is disabled" do
      before do
        extend_list
        plugin_instance.stubs(:enabled?).returns(false)
      end

      it "does not return the provided values" do
        expect(UserHistory.staff_actions).not_to be_blank
        expect(UserHistory.staff_actions).not_to include(:new_action, :another_action)
      end
    end
  end

  describe "#register_emoji" do
    before { Plugin::CustomEmoji.clear_cache }

    after { Plugin::CustomEmoji.clear_cache }

    it "allows to register an emoji" do
      Plugin::Instance.new.register_emoji("foo", "/foo/bar.png")

      custom_emoji = Emoji.custom.first

      expect(custom_emoji.name).to eq("foo")
      expect(custom_emoji.url).to eq("/foo/bar.png")
      expect(custom_emoji.group).to eq(Emoji::DEFAULT_GROUP)
    end

    it "allows to register an emoji with a group" do
      Plugin::Instance.new.register_emoji("bar", "/baz/bar.png", "baz")

      custom_emoji = Emoji.custom.first

      expect(custom_emoji.name).to eq("bar")
      expect(custom_emoji.url).to eq("/baz/bar.png")
      expect(custom_emoji.group).to eq("baz")
    end

    it "sanitizes emojis' names" do
      Plugin::Instance.new.register_emoji("?", "/baz/bar.png", "baz")
      Plugin::Instance.new.register_emoji("?test?!!", "/foo/bar.png", "baz")
      Plugin::Instance.new.register_emoji("+1", "/foo/bar.png", "baz")
      Plugin::Instance.new.register_emoji("test!-1", "/foo/bar.png", "baz")

      expect(Emoji.custom.first.name).to eq("_")
      expect(Emoji.custom.second.name).to eq("_test_")
      expect(Emoji.custom.third.name).to eq("+1")
      expect(Emoji.custom.fourth.name).to eq("test_-1")
    end
  end

  describe "#replace_flags" do
    after do
      PostActionType.replace_flag_settings(nil)
      Flag.reset_flag_settings!
    end

    let(:original_flags) { PostActionType.flag_settings }

    it "adds a new flag" do
      highest_flag_id = ReviewableScore.types.values.max
      flag_name = :new_flag

      plugin_instance.replace_flags(settings: original_flags) do |settings, next_flag_id|
        settings.add(next_flag_id, flag_name)
      end

      expect(PostActionType.flag_settings.flag_types.keys).to include(flag_name)
      expect(PostActionType.flag_settings.flag_types.values.max).to eq(highest_flag_id + 1)
    end

    it "adds a new score type after adding a new flag" do
      highest_flag_id = ReviewableScore.types.values.max
      new_score_type = :new_score_type

      plugin_instance.replace_flags(
        settings: original_flags,
        score_type_names: [new_score_type],
      ) { |settings, next_flag_id| settings.add(next_flag_id, :new_flag) }

      expect(PostActionType.flag_settings.flag_types.values.max).to eq(highest_flag_id + 1)
      expect(ReviewableScore.types.keys).to include(new_score_type)
      expect(ReviewableScore.types.values.max).to eq(highest_flag_id + 2)
    end
  end

  describe "#add_api_key_scope" do
    after { DiscoursePluginRegistry.reset! }

    it "adds a custom api key scope" do
      actions = %w[admin/groups#create]
      plugin_instance.add_api_key_scope(:groups, create: { actions: actions })

      expect(ApiKeyScope.scope_mappings.dig(:groups, :create, :actions)).to contain_exactly(
        *actions,
      )
    end

    it "retains path parameters and replaces conflicting mapping arrays" do
      plugin_instance.add_api_key_scope(
        :topics,
        read: {
          actions: %w[topics#show],
          path_params: %i[topic_id],
        },
      )

      mapping = ApiKeyScope.scope_mappings.dig(:topics, :read)

      expect(mapping[:actions]).to eq(%w[topics#show])
      expect(mapping[:path_params]).to eq(%i[topic_id])
    end
  end

  describe "#add_directory_column" do
    let!(:plugin) { Plugin::Instance.new }

    before { DirectoryItem.clear_plugin_queries }

    after { DirectoryColumn.clear_plugin_directory_columns }

    describe "with valid column name" do
      let(:column_name) { "random_c" }

      before do
        DB.exec("ALTER TABLE directory_items ADD COLUMN IF NOT EXISTS #{column_name} integer")
      end

      after do
        DB.exec("ALTER TABLE directory_items DROP COLUMN IF EXISTS #{column_name}")
        DiscourseEvent.all_off("before_directory_refresh")
      end

      it "creates a directory column record when directory items are refreshed" do
        plugin.add_directory_column(
          column_name,
          query: "SELECT COUNT(*) FROM users",
          icon: "recycle",
        )
        expect(
          DirectoryColumn.find_by(name: column_name, icon: "recycle", enabled: false),
        ).not_to be_present

        DirectoryItem.refresh!
        expect(
          DirectoryColumn.find_by(name: column_name, icon: "recycle", enabled: false),
        ).to be_present
      end
    end

    it "errors when the column_name contains invalid characters" do
      expect {
        plugin.add_directory_column("Capital", query: "SELECT COUNT(*) FROM users", icon: "recycle")
      }.to raise_error(RuntimeError)

      expect {
        plugin.add_directory_column(
          "has space",
          query: "SELECT COUNT(*) FROM users",
          icon: "recycle",
        )
      }.to raise_error(RuntimeError)

      expect {
        plugin.add_directory_column(
          "has_number_1",
          query: "SELECT COUNT(*) FROM users",
          icon: "recycle",
        )
      }.to raise_error(RuntimeError)
    end
  end

  describe "#register_site_categories_callback" do
    fab!(:category)

    let(:instance) { Plugin::Instance.new }
    let(:site_guardian) { Guardian.new }
    let(:site) { Site.new(site_guardian) }

    before do
      allow(instance).to receive(:enabled?).and_call_original
      instance.register_site_categories_callback do |categories, guardian|
        categories.each { |category| category[:test_field] = "test" }

        expect(guardian).to eq(site_guardian)
      end
    end

    after do
      Site.clear_cache
      Site.categories_callbacks.clear
    end

    it "adds a callback to the Site#categories" do
      expect(site.categories.first[:test_field]).to eq("test")
    end

    context "when the plugin is disabled" do
      before { allow(instance).to receive(:enabled?).and_return(false) }

      it "does not run the callback" do
        expect(site.categories.first[:test_field]).to be_blank
      end
    end
  end

  describe "#register_topic_list_preload_user_ids" do
    subject(:preload_user_ids) { TopicList.preload_user_ids(stub, [], stub) }

    let(:instance) { Plugin::Instance.new }

    before do
      allow(instance).to receive(:enabled?).and_call_original
      instance.register_topic_list_preload_user_ids { |topics, user_ids, object| [1] }
    end

    after { TopicList.instance_variable_set(:@preload_user_ids, nil) }

    it "adds a callback to TopicList.preload_user_ids" do
      expect(preload_user_ids).to include(1)
    end

    context "when the plugin is disabled" do
      before { allow(instance).to receive(:enabled?).and_return(false) }

      it "does not run the callback" do
        expect(preload_user_ids).to be_empty
      end
    end
  end

  describe "#register_notification_consolidation_plan" do
    let(:plugin) { Plugin::Instance.new }

    fab!(:topic)

    after { DiscoursePluginRegistry.reset_register!(:notification_consolidation_plans) }

    it "fails when the received object is not a consolidation plan" do
      expect { plugin.register_notification_consolidation_plan(Object.new) }.to raise_error(
        ArgumentError,
      )
    end

    it "registers a consolidation plan and uses it" do
      plan =
        Notifications::ConsolidateNotifications.new(
          from: Notification.types[:code_review_commit_approved],
          to: Notification.types[:code_review_commit_approved],
          threshold: 1,
          consolidation_window: 1.minute,
          unconsolidated_query_blk: ->(notifications, _data) do
            notifications.where("(data::json ->> 'consolidated') IS NULL")
          end,
          consolidated_query_blk: ->(notifications, _data) do
            notifications.where("(data::json ->> 'consolidated') IS NOT NULL")
          end,
        ).set_mutations(
          set_data_blk: ->(notification) { notification.data_hash.merge(consolidated: true) },
        )

      plugin.register_notification_consolidation_plan(plan)

      create_notification!
      create_notification!

      expect(commit_approved_notifications.count).to eq(1)
      consolidated_notification = commit_approved_notifications.last
      expect(consolidated_notification.data_hash[:consolidated]).to eq(true)
    end

    def commit_approved_notifications
      Notification.where(
        user: topic.user,
        notification_type: Notification.types[:code_review_commit_approved],
      )
    end

    def create_notification!
      Notification.consolidate_or_create!(
        notification_type: Notification.types[:code_review_commit_approved],
        topic_id: topic.id,
        user: topic.user,
        data: {
        },
      )
    end
  end

  describe "#register_upcoming_change_conditional_display" do
    let(:plugin) { Plugin::Instance.new }

    before { allow(DiscoursePluginRegistry).to receive(:clear_modifiers!) }

    after do
      DiscoursePluginRegistry.reset_register!(:upcoming_change_conditional_display_callbacks)
    end

    it "requires a block" do
      expect {
        plugin.register_upcoming_change_conditional_display(:enable_upload_debug_mode)
      }.to raise_error(ArgumentError, "block is required")
    end

    it "registers a conditional display callback" do
      plugin.register_upcoming_change_conditional_display(:enable_upload_debug_mode) { false }

      callback = DiscoursePluginRegistry.upcoming_change_conditional_display_callbacks.first
      expect(callback[:setting_name]).to eq(:enable_upload_debug_mode)
      expect(callback[:callback]).to be_a(Proc)
    end

    it "normalizes setting names to symbols" do
      plugin.register_upcoming_change_conditional_display("enable_upload_debug_mode") { true }

      callback = DiscoursePluginRegistry.upcoming_change_conditional_display_callbacks.first
      expect(callback[:setting_name]).to eq(:enable_upload_debug_mode)
    end
  end

  describe "#register_email_unsubscriber" do
    let(:plugin) { Plugin::Instance.new }

    after { DiscoursePluginRegistry.reset_register!(:email_unsubscribers) }

    it "doesn't let you override core unsubscribers" do
      expect {
        plugin.register_email_unsubscriber(UnsubscribeKey::ALL_TYPE, Object)
      }.to raise_error(ArgumentError)
    end

    it "finds the plugin's custom unsubscriber" do
      new_unsubscriber_type = "new_type"
      key = UnsubscribeKey.new(unsubscribe_key_type: new_unsubscriber_type)
      CustomUnsubscriber = Class.new(EmailControllerHelper::BaseEmailUnsubscriber)

      plugin.register_email_unsubscriber(new_unsubscriber_type, CustomUnsubscriber)

      expect(UnsubscribeKey.get_unsubscribe_strategy_for(key).class).to eq(CustomUnsubscriber)
    end
  end

  describe "#register_stat", isolated_stat_registry: true do
    let(:plugin) { Plugin::Instance.new }

    before { DiscoursePluginRegistry.stubs(:_raw_stats).returns([]) }

    it "registers an about stat group correctly" do
      stats = { :last_day => 1, "7_days" => 10, "30_days" => 100, :count => 1000 }
      plugin.register_stat("some_group") { stats }
      expect(Stat.all_stats.with_indifferent_access).to match(
        hash_including(
          some_group_last_day: 1,
          some_group_7_days: 10,
          some_group_30_days: 100,
          some_group_count: 1000,
        ),
      )
    end

    it "does not allow duplicate named stat groups" do
      stats = { :last_day => 1, "7_days" => 10, "30_days" => 100, :count => 1000 }
      plugin.register_stat("some_group") { stats }
      plugin.register_stat("some_group") { stats }
      expect(DiscoursePluginRegistry.stats.count).to eq(1)
    end

    it "allows the same name under different stat_types" do
      stats = { count: 1 }
      plugin.register_stat("total", stat_type: :foo) { stats }
      plugin.register_stat("total", stat_type: :bar) { stats }
      plugin.register_stat("total", stat_type: :foo) { stats }

      expect(DiscoursePluginRegistry.stats.count).to eq(2)
      expect(Stat.all_stats.with_indifferent_access).to match(
        hash_including(foo: { total_count: 1 }, bar: { total_count: 1 }),
      )
    end
  end

  describe "#register_user_destroyer_on_content_deletion_callback" do
    let(:plugin) { Plugin::Instance.new }

    after { DiscoursePluginRegistry.reset_register!(:user_destroyer_on_content_deletion_callbacks) }

    fab!(:user)

    it "calls the callback when the UserDestroyer runs with the delete_posts opt set to true" do
      callback_called = false

      cb = Proc.new { callback_called = true }
      plugin.register_user_destroyer_on_content_deletion_callback(cb)

      UserDestroyer.new(Discourse.system_user).destroy(user, { delete_posts: true })

      expect(callback_called).to eq(true)
    end

    it "doesn't run the callback when delete_posts opt is not true" do
      callback_called = false

      cb = Proc.new { callback_called = true }
      plugin.register_user_destroyer_on_content_deletion_callback(cb)

      UserDestroyer.new(Discourse.system_user).destroy(user, {})

      expect(callback_called).to eq(false)
    end
  end

  describe "#register_admin_dashboard_report_source" do
    let(:plugin) { Plugin::Instance.new }
    let(:fake_provider) do
      Class.new(AdminDashboard::Reports::SourceProvider) { def self.source_name = "fake_source" }
    end

    after do
      DiscoursePluginRegistry._raw_admin_dashboard_report_sources.reject! do |entry|
        entry[:value] == fake_provider
      end
    end

    it "raises when the argument isn't a SourceProvider subclass" do
      expect { plugin.register_admin_dashboard_report_source(Object) }.to raise_error(
        ArgumentError,
        /AdminDashboard::Reports::SourceProvider/,
      )
    end

    it "raises when the argument isn't a class at all" do
      expect { plugin.register_admin_dashboard_report_source("nope") }.to raise_error(
        ArgumentError,
        /AdminDashboard::Reports::SourceProvider/,
      )
    end

    it "raises when a different provider already claims the source_name" do
      plugin.register_admin_dashboard_report_source(fake_provider)

      conflicting =
        Class.new(AdminDashboard::Reports::SourceProvider) { def self.source_name = "fake_source" }

      expect { plugin.register_admin_dashboard_report_source(conflicting) }.to raise_error(
        ArgumentError,
        /already registered/,
      )
    end

    it "is idempotent when the same class is registered twice (e.g. plugin reload)" do
      plugin.register_admin_dashboard_report_source(fake_provider)

      expect do plugin.register_admin_dashboard_report_source(fake_provider) end.not_to change {
        DiscoursePluginRegistry._raw_admin_dashboard_report_sources.count do |entry|
          entry[:value] == fake_provider
        end
      }
    end

    it "raises against core source_name collisions too" do
      core_clash =
        Class.new(AdminDashboard::Reports::SourceProvider) { def self.source_name = "core_report" }

      expect { plugin.register_admin_dashboard_report_source(core_clash) }.to raise_error(
        ArgumentError,
        /already registered/,
      )
    end
  end

  describe "#register_homepage" do
    before { plugin_instance.stubs(:enabled?).returns(true) }

    it "registers a homepage while the plugin is enabled" do
      plugin_instance.register_homepage(
        :sample_homepage,
        name: "sample_plugin.homepage.title",
        path: "/sample-homepage",
        route: "sample_plugin/homepage#index",
        anonymous: true,
      )

      expect(DiscoursePluginRegistry.homepage_options).to contain_exactly(
        {
          id: "sample_homepage",
          name: "sample_plugin.homepage.title",
          path: "/sample-homepage",
          route: "sample_plugin/homepage#index",
          anonymous: true,
          server_side: false,
          enabled: nil,
          available: nil,
        },
      )

      plugin_instance.stubs(:enabled?).returns(false)
      expect(DiscoursePluginRegistry.homepage_options).to be_empty
    end

    it "rejects invalid and duplicate registrations" do
      expect do
        plugin_instance.register_homepage(
          "not valid",
          name: "plugin.homepage",
          path: "/plugin",
          route: "plugin#index",
        )
      end.to raise_error(ArgumentError, /homepage id/)

      expect do
        plugin_instance.register_homepage(
          "latest",
          name: "plugin.latest",
          path: "/plugin-latest",
          route: "plugin#latest",
        )
      end.to raise_error(ArgumentError, /already registered/)

      expect do
        plugin_instance.register_homepage(
          "other_homepage",
          name: "plugin.other_homepage",
          path: "/other",
          route: "plugin#other",
          server_side: nil,
        )
      end.to raise_error(ArgumentError, /server_side/)

      expect do
        plugin_instance.register_homepage(
          "other_homepage",
          name: "plugin.other_homepage",
          path: "other",
          route: "plugin#other",
        )
      end.to raise_error(ArgumentError, /path/)

      expect do
        plugin_instance.register_homepage(
          "other_homepage",
          name: "plugin.other_homepage",
          path: "/other",
          route: "plugin#other",
          available: true,
        )
      end.to raise_error(ArgumentError, /available/)

      expect do
        plugin_instance.register_homepage(
          "other_homepage",
          name: "plugin.other_homepage",
          path: "/other",
          route: "plugin#other",
          enabled: true,
        )
      end.to raise_error(ArgumentError, /enabled/)

      plugin_instance.register_homepage(
        "sample_homepage",
        name: "plugin.homepage",
        path: "/sample-homepage",
        route: "plugin#index",
      )

      expect do
        plugin_instance.register_homepage(
          "sample_homepage",
          name: "plugin.other_homepage",
          path: "/other",
          route: "plugin#other",
        )
      end.to raise_error(ArgumentError, /already registered/)
    end

    it "allows distinct IDs that normalize to the same Rails helper name" do
      plugin_instance.register_homepage(
        "sample-homepage",
        name: "plugin.hyphenated",
        path: "/hyphenated",
        route: "plugin#hyphenated",
      )
      plugin_instance.register_homepage(
        "sample_homepage",
        name: "plugin.underscored",
        path: "/underscored",
        route: "plugin#underscored",
      )

      expect(DiscoursePluginRegistry.homepage_options.pluck(:id)).to include(
        "sample-homepage",
        "sample_homepage",
      )
    end
  end

  describe "#register_admin_dashboard_section" do
    let(:plugin) { Plugin::Instance.new }

    after do
      DiscoursePluginRegistry._raw_admin_dashboard_sections.reject! do |entry|
        entry[:value][:id] == "fake_section"
      end
    end

    it "registers a section with a valid id without settings" do
      plugin.register_admin_dashboard_section(id: "fake_section") { {} }

      entry = DiscoursePluginRegistry.admin_dashboard_sections.find { |s| s[:id] == "fake_section" }
      expect(entry[:settings]).to be_nil
    end

    it "rejects section ids with URL-significant characters" do
      %w[support/metrics support%2Fmetrics support?period=weekly].each do |id|
        expect { plugin.register_admin_dashboard_section(id: id) { {} } }.to raise_error(
          ArgumentError,
          "Dashboard section id must contain only ASCII letters, digits, hyphens, and underscores",
        )
      end
    end

    it "registers a section with settings, normalizing keys to strings" do
      setting_class =
        Class.new do
          def self.permit
            [:category_id]
          end

          def self.validate(attrs)
            attrs
          end
        end

      plugin.register_admin_dashboard_section(
        id: "fake_section",
        settings: {
          category_id: setting_class,
        },
      ) { {} }

      entry = DiscoursePluginRegistry.admin_dashboard_sections.find { |s| s[:id] == "fake_section" }
      expect(entry[:settings]).to eq({ "category_id" => setting_class })
    end

    it "raises when a setting class doesn't respond to .validate" do
      setting_class =
        Class.new do
          def self.permit
            []
          end
        end

      expect {
        plugin.register_admin_dashboard_section(
          id: "fake_section",
          settings: {
            "x" => setting_class,
          },
        ) { {} }
      }.to raise_error(ArgumentError, /must respond to .permit and .validate/)
    end

    it "raises when a setting class doesn't respond to .permit" do
      setting_class =
        Class.new do
          def self.validate(attrs)
            attrs
          end
        end

      expect {
        plugin.register_admin_dashboard_section(
          id: "fake_section",
          settings: {
            "x" => setting_class,
          },
        ) { {} }
      }.to raise_error(ArgumentError, /must respond to .permit and .validate/)
    end
  end

  describe "#register_modifier" do
    let(:plugin) { Plugin::Instance.new }

    after { DiscoursePluginRegistry.clear_modifiers! }

    it "allows modifier registration" do
      plugin.register_modifier(:magic_sum_modifier) { |a, b| a + b }

      sum = DiscoursePluginRegistry.apply_modifier(:magic_sum_modifier, 1, 2)
      expect(sum).to eq(3)
    end
  end

  describe "#add_request_rate_limiter" do
    after { Middleware::RequestTracker.reset_rate_limiters_stack }

    it "raises an error when both `after` and `before` are provided" do
      plugin = Plugin::Instance.new

      expect do
        plugin.add_request_rate_limiter(
          identifier: :some_identifier,
          key: ->(request) { request.ip },
          activate_when: ->(request) { request.ip == "1.2.3.4" },
          after: 0,
          before: 0,
        )
      end.to raise_error(ArgumentError, "only one of `after` or `before` can be provided")
    end

    it "raises an error when `after` is invalid" do
      plugin = Plugin::Instance.new

      expect {
        plugin.add_request_rate_limiter(
          identifier: :some_identifier,
          key: ->(request) { request.ip },
          activate_when: ->(request) { request.ip == "1.2.3.4" },
          after: 0,
        )
      }.to raise_error(
        ArgumentError,
        "0 is not a valid value. Must be one of RequestTracker::RateLimiters::User, RequestTracker::RateLimiters::HealthCheck, RequestTracker::RateLimiters::IP",
      )
    end

    it "raises an error when `before` is invalid" do
      plugin = Plugin::Instance.new

      expect {
        plugin.add_request_rate_limiter(
          identifier: :some_identifier,
          key: ->(request) { request.ip },
          activate_when: ->(request) { request.ip == "1.2.3.4" },
          before: 0,
        )
      }.to raise_error(
        ArgumentError,
        "0 is not a valid value. Must be one of RequestTracker::RateLimiters::User, RequestTracker::RateLimiters::HealthCheck, RequestTracker::RateLimiters::IP",
      )
    end

    it "can prepend a rate limiter to `Middleware::RequestTracker.rate_limiters_stack`" do
      plugin = Plugin::Instance.new

      plugin.add_request_rate_limiter(
        identifier: :some_identifier,
        key: ->(request) { "crawlers" },
        activate_when: ->(request) { request.user_agent =~ /crawler/ },
      )

      rate_limiter = Middleware::RequestTracker.rate_limiters_stack[0]

      expect(rate_limiter.superclass).to eq(RequestTracker::RateLimiters::Base)
    end

    it "can insert a rate limiter before a specific rate limiter in `Middleware::RequestTracker.rate_limiters_stack`" do
      plugin = Plugin::Instance.new

      plugin.add_request_rate_limiter(
        identifier: :some_identifier,
        key: ->(request) { "crawlers" },
        activate_when: ->(request) { request.user_agent =~ /crawler/ },
        before: RequestTracker::RateLimiters::IP,
      )

      expect(Middleware::RequestTracker.rate_limiters_stack[0]).to eq(
        RequestTracker::RateLimiters::User,
      )

      expect(Middleware::RequestTracker.rate_limiters_stack[1]).to eq(
        RequestTracker::RateLimiters::HealthCheck,
      )

      expect(Middleware::RequestTracker.rate_limiters_stack[2].superclass).to eq(
        RequestTracker::RateLimiters::Base,
      )

      expect(Middleware::RequestTracker.rate_limiters_stack[3]).to eq(
        RequestTracker::RateLimiters::IP,
      )
    end

    it "can insert a rate limiter after a specific rate limiter in `Middleware::RequestTracker.rate_limiters_stack`" do
      plugin = Plugin::Instance.new

      plugin.add_request_rate_limiter(
        identifier: :some_identifier,
        key: ->(request) { "crawlers" },
        activate_when: ->(request) { request.user_agent =~ /crawler/ },
        after: RequestTracker::RateLimiters::IP,
      )

      expect(Middleware::RequestTracker.rate_limiters_stack[0]).to eq(
        RequestTracker::RateLimiters::User,
      )

      expect(Middleware::RequestTracker.rate_limiters_stack[1]).to eq(
        RequestTracker::RateLimiters::HealthCheck,
      )

      expect(Middleware::RequestTracker.rate_limiters_stack[2]).to eq(
        RequestTracker::RateLimiters::IP,
      )

      expect(Middleware::RequestTracker.rate_limiters_stack[3].superclass).to eq(
        RequestTracker::RateLimiters::Base,
      )
    end
  end

  describe "#full_admin_route" do
    context "when there is no admin route defined for the plugin" do
      context "if the plugin has more than one setting" do
        before do
          plugin_instance.stubs(:plugin_settings).returns(
            { enabled_setting: plugin_instance.name, other_setting: plugin_instance.name },
          )
        end

        it "returns the default settings route" do
          expect(plugin_instance.full_admin_route).to eq(
            {
              auto_generated: true,
              full_location: "adminPlugins.show",
              label: "discourse_sample_plugin.title",
              location: "discourse-sample-plugin",
              use_new_show_route: true,
            },
          )
        end
      end

      context "if the plugin has only one setting (which is the enabled setting)" do
        before do
          plugin_instance.stubs(:plugin_settings).returns({ enabled_setting: plugin_instance.name })
        end

        it "returns nothing" do
          expect(plugin_instance.full_admin_route).to be_nil
        end
      end

      context "if the plugin is not configurable" do
        before { plugin_instance.stubs(:configurable?).returns(false) }

        it "returns nothing" do
          expect(plugin_instance.full_admin_route).to be_nil
        end
      end
    end

    context "when there is an admin route defined for the plugin" do
      context "when using the new show route" do
        before { plugin_instance.add_admin_route("test", "testIndex", use_new_show_route: true) }

        it "returns the correct details" do
          expect(plugin_instance.full_admin_route).to eq(
            {
              auto_generated: false,
              full_location: "adminPlugins.show",
              label: "test",
              location: "testIndex",
              use_new_show_route: true,
            },
          )
        end
      end

      context "when not using the new show route" do
        before { plugin_instance.add_admin_route("test", "testIndex") }

        it "returns the correct details" do
          expect(plugin_instance.full_admin_route).to eq(
            {
              auto_generated: false,
              full_location: "adminPlugins.testIndex",
              label: "test",
              location: "testIndex",
              use_new_show_route: false,
            },
          )
        end
      end
    end
  end

  describe "#register_admin_config_login_route" do
    after { DiscoursePluginRegistry.clear_modifiers! }

    it "registers a new admin config login route" do
      plugin = Plugin::Instance.new nil, "/tmp/test.rb"
      plugin.register_admin_config_login_route("plugin_route")

      expect(DiscoursePluginRegistry.admin_config_login_routes).to include("plugin_route")
    end
  end

  describe "#register_search_index" do
    let(:plugin) { Plugin::Instance.new }
    let(:model_class) { User }
    let(:search_data_class) { double }
    let(:search_data) { ->(record, indexer_helper) { { a_weight: "test", d_weight: "content" } } }
    let(:load_unindexed_record_ids) { -> { [1, 2, 3] } }

    after { DiscoursePluginRegistry.reset! }

    it "registers a search handler with the correct parameters" do
      plugin.register_search_index(
        model_class: model_class,
        search_data_class: search_data_class,
        index_version: 1,
        search_data: search_data,
        load_unindexed_record_ids: load_unindexed_record_ids,
      )

      expect(DiscoursePluginRegistry.search_handlers.count).to eq(1)

      handler = DiscoursePluginRegistry.search_handlers.first
      expect(handler[:table_name]).to eq("user")
      expect(handler[:model_class]).to eq(model_class)
      expect(handler[:search_data_class]).to eq(search_data_class)
      expect(handler[:index_version]).to eq(1)
      expect(handler[:search_data]).to eq(search_data)
      expect(handler[:load_unindexed_record_ids]).to eq(load_unindexed_record_ids)
      expect(handler[:enabled].call).to eq(true)
    end

    it "allows custom enabled callback" do
      plugin.register_search_index(
        model_class: model_class,
        search_data_class: search_data_class,
        index_version: 1,
        search_data: search_data,
        load_unindexed_record_ids: load_unindexed_record_ids,
        enabled: -> { false },
      )

      handler = DiscoursePluginRegistry.search_handlers.first
      expect(handler[:enabled].call).to eq(false)
    end
  end
end
