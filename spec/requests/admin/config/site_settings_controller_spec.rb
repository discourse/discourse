# frozen_string_literal: true

RSpec.describe Admin::Config::SiteSettingsController do
  fab!(:admin)
  fab!(:user)

  describe "#index" do
    context "when not logged in" do
      it "returns 404" do
        get "/admin/config/site_settings.json"
        expect(response.status).to eq(404)
      end
    end

    context "when not admin" do
      before { sign_in(user) }

      it "returns 404" do
        get "/admin/config/site_settings.json"
        expect(response.status).to eq(404)
      end
    end

    context "when logged in as admin" do
      before { sign_in(admin) }

      it "returns 400 when no filter_names are provided" do
        get "/admin/config/site_settings.json"
        expect(response.status).to eq(400)
      end

      it "returns 400 when no filter_area is invalid" do
        get "/admin/config/site_settings.json", params: { filter_area: "invalid area" }
        expect(response.status).to eq(400)
      end

      it "includes only certain allowed hidden settings" do
        get "/admin/config/site_settings.json",
            params: {
              filter_names: [
                Admin::Config::SiteSettingsController::ADMIN_CONFIG_AREA_ALLOWLISTED_HIDDEN_SETTINGS,
              ],
            }
        expect(
          response.parsed_body["site_settings"].find do |s|
            s["setting"] ==
              Admin::Config::SiteSettingsController::ADMIN_CONFIG_AREA_ALLOWLISTED_HIDDEN_SETTINGS.first.to_s
          end,
        ).to be_present
        get "/admin/config/site_settings.json", params: { filter_names: ["max_category_nesting"] }
        expect(
          response.parsed_body["site_settings"].find { |s| s["setting"] == "max_category_nesting" },
        ).to be_nil
      end

      it "returns site settings by exact name" do
        get "/admin/config/site_settings.json",
            params: {
              filter_names: %w[site_description enforce_second_factor],
            }
        expect(response.status).to eq(200)
        expect(response.parsed_body["site_settings"].map { |s| s["setting"] }).to match_array(
          %w[site_description enforce_second_factor],
        )
        expect(response.parsed_body["site_settings"].pluck("has_history")).to eq([nil, nil])
      end

      it "lists the settings that depend on a setting" do
        get "/admin/config/site_settings.json", params: { filter_names: ["enable_form_templates"] }

        expect(response.parsed_body["site_settings"].first["dependents"]).to include(
          {
            "setting" => "max_form_template_title_length",
            "humanized_name" => "Max form template title length",
          },
        )
      end

      it "returns the default locale when asked for by name" do
        get "/admin/config/site_settings.json",
            params: {
              filter_names: %w[default_locale allowed_user_locales],
            }
        expect(response.parsed_body["site_settings"].map { |s| s["setting"] }).to match_array(
          %w[default_locale allowed_user_locales],
        )
      end

      # parity: localization.default-locale
      it "returns the default locale by name, only when asked for" do
        names = ->(*filter) do
          get "/admin/config/site_settings.json", params: { filter_names: filter }
          response.parsed_body["site_settings"].map { _1["setting"] }
        end

        expect(names.("default_locale", "title")).to contain_exactly("default_locale", "title")
        expect(names.("title")).to eq(["title"])
      end

      it "includes setting history flags in one query when filtered by plugin" do
        plugins = Discourse.plugins_by_name.merge("test-plugin" => Plugin::Instance.new)
        plugin_settings =
          SiteSetting.plugins.merge(title: "test-plugin", site_description: "test-plugin")
        Discourse.stubs(:plugins_by_name).returns(plugins)
        SiteSetting.stubs(:plugins).returns(plugin_settings)
        StaffActionLogger.new(admin).log_site_setting_change("title", SiteSetting.title, "Changed")
        StaffActionLogger.new(admin).log_site_setting_change("title", "Changed", SiteSetting.title)
        UserHistory.create!(
          acting_user: admin,
          action: UserHistory.actions[:change_theme_site_setting],
          subject: "site_description",
        )

        queries =
          track_sql_queries do
            get "/admin/config/site_settings.json", params: { plugin: "test-plugin" }
          end

        expect(response.status).to eq(200)
        expect(
          response.parsed_body["site_settings"].pluck("setting", "has_history"),
        ).to contain_exactly(["title", true], ["site_description", false])
        expect(queries.grep(/\bFROM "?user_histories\b/i).size).to eq(1)
      end

      # parity: plugins.show.settings.disabled
      it "returns the settings of a plugin that is off" do
        plugin = Plugin::Instance.new
        plugin.stubs(:enabled?).returns(false)
        Discourse.stubs(:plugins_by_name).returns("off-plugin" => plugin)
        SiteSetting.stubs(:plugins).returns(title: "off-plugin")

        get "/admin/config/site_settings.json", params: { plugin: "off-plugin" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["site_settings"].pluck("setting")).to eq(["title"])
      end

      it "returns site settings by area" do
        get "/admin/config/site_settings.json", params: { filter_area: "flags" }
        expect(response.status).to eq(200)
        expect(response.parsed_body["site_settings"].map { |s| s["setting"] }).to match_array(
          %w[
            flag_post_allowed_groups
            allow_all_users_to_flag_illegal_content
            email_address_to_report_illegal_content
            silence_new_user_sensitivity
            num_users_to_silence_new_user
            flag_sockpuppets
            num_flaggers_to_close_topic
            auto_respond_to_flag_actions
            high_trust_flaggers_auto_hide_posts
            max_flags_per_day
            tl2_additional_flags_per_day_multiplier
            tl3_additional_flags_per_day_multiplier
            tl4_additional_flags_per_day_multiplier
          ],
        )
      end

      it "returns only admin API key settings for the api_keys area" do
        get "/admin/config/site_settings.json", params: { filter_area: "api_keys" }
        expect(response.status).to eq(200)
        expect(
          response.parsed_body["site_settings"].map { |setting| setting["setting"] },
        ).to match_array(%w[revoke_api_keys_unused_days api_key_default_allowed_ips])
      end

      it "returns the value and default of a filtered secret setting to an admin browser session" do
        SiteSetting.discourse_connect_secret = "shjkfdhsfkjh2"

        get "/admin/config/site_settings.json",
            params: {
              filter_names: %w[discourse_connect_secret],
            }

        setting = response.parsed_body["site_settings"].first
        expect(setting["value"]).to eq("shjkfdhsfkjh2")
        expect(setting["default"]).to eq("")
      end
    end

    context "when authenticated with an all-users read-only API key" do
      let(:api_key) { Fabricate(:read_only_api_key, user: nil, created_by: admin) }

      let(:api_headers) { { "Api-Key" => api_key.key, "Api-Username" => admin.username } }

      let(:settings_by_name) do
        response.parsed_body["site_settings"].index_by { |setting| setting["setting"] }
      end

      before do
        SiteSetting.discourse_connect_url = "https://idp.example.com/sso"
        SiteSetting.discourse_connect_secret = "shjkfdhsfkjh2"
      end

      it "does not expose the value or default of a filtered secret setting" do
        get "/admin/config/site_settings.json",
            params: {
              filter_names: %w[discourse_connect_secret site_description],
            },
            headers: api_headers

        expect(response.status).to eq(200)
        expect(settings_by_name["discourse_connect_secret"]).to include(
          "secret" => true,
          "value" => nil,
          "default" => nil,
        )
        expect(settings_by_name["site_description"]).to include(
          "value" => SiteSetting.site_description,
          "default" => SiteSetting.defaults.get(:site_description).to_s,
        )
      end

      it "preserves plugin history flags while redacting secret settings" do
        plugins = Discourse.plugins_by_name.merge("test-plugin" => Plugin::Instance.new)
        plugin_settings =
          SiteSetting.plugins.merge(discourse_connect_secret: "test-plugin", title: "test-plugin")
        Discourse.stubs(:plugins_by_name).returns(plugins)
        SiteSetting.stubs(:plugins).returns(plugin_settings)
        StaffActionLogger.new(admin).log_site_setting_change("title", SiteSetting.title, "Changed")

        get "/admin/config/site_settings.json",
            params: {
              plugin: "test-plugin",
            },
            headers: api_headers

        expect(response.status).to eq(200)
        expect(settings_by_name.keys).to contain_exactly("discourse_connect_secret", "title")
        expect(settings_by_name["title"]).to include(
          "has_history" => true,
          "value" => SiteSetting.title,
        )
        expect(settings_by_name["discourse_connect_secret"]).to include(
          "has_history" => false,
          "value" => nil,
          "default" => nil,
        )
      end
    end
  end
end
