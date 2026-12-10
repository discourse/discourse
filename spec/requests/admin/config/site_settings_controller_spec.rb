# frozen_string_literal: true

RSpec.describe Admin::Config::SiteSettingsController do
  fab!(:admin)
  fab!(:user)

  describe "#index" do
    it "filters DiscourseConnect trust settings even when requested by name by a bot admin" do
      key = Fabricate(:api_key, user: Fabricate(:bot, admin: true), scope_mode: :global)
      get "/admin/config/site_settings.json",
          params: {
            filter_names: %w[
              title
              discourse_connect_url
              discourse_connect_secret
              discourse_connect_provider_secrets
            ],
          },
          headers: {
            HTTP_API_KEY: key.key,
          }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body.fetch("site_settings").pluck("setting")).to contain_exactly(
        "title",
      )
    end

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
        expect(response.parsed_body["site_settings"].map { |s| s["setting"] }).to match_array(
          %w[revoke_api_keys_unused_days],
        )
      end
    end
  end
end
