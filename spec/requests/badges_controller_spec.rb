# frozen_string_literal: true

RSpec.describe BadgesController do
  fab!(:badge)
  fab!(:user)

  before { SiteSetting.enable_badges = true }

  describe "#index" do
    it "returns all badges" do
      get "/badges.json"

      expect(response.status).to eq(200)
      parsed = response.parsed_body
      expect(parsed["badges"].length).to eq(Badge.enabled.count)
      expect(response.headers["X-Robots-Tag"]).to eq("noindex")
    end

    it "does not expose disabled badges via XHR requests" do
      disabled_badge = Fabricate(:badge, enabled: false)

      get "/badges.json", headers: { "HTTP_X_REQUESTED_WITH" => "XMLHttpRequest" }

      expect(response.status).to eq(200)
      badge_ids = response.parsed_body["badges"].map { |b| b["id"] }
      expect(badge_ids).not_to include(disabled_badge.id)
    end

    it "does not expose non-listable badges via XHR requests" do
      non_listable_badge = Fabricate(:badge, listable: false)

      get "/badges.json", headers: { "HTTP_X_REQUESTED_WITH" => "XMLHttpRequest" }

      expect(response.status).to eq(200)
      badge_ids = response.parsed_body["badges"].map { |b| b["id"] }
      expect(badge_ids).not_to include(non_listable_badge.id)
    end

    it "allows staff to see disabled and non-listable badges via XHR requests" do
      admin = Fabricate(:admin)
      disabled_badge = Fabricate(:badge, enabled: false)
      non_listable_badge = Fabricate(:badge, listable: false)

      sign_in(admin)
      get "/badges.json", headers: { "HTTP_X_REQUESTED_WITH" => "XMLHttpRequest" }

      expect(response.status).to eq(200)
      badge_ids = response.parsed_body["badges"].map { |b| b["id"] }
      expect(badge_ids).to include(disabled_badge.id)
      expect(badge_ids).to include(non_listable_badge.id)
    end

    it "filters disabled and non-listable badges for staff on non-XHR requests" do
      admin = Fabricate(:admin)
      disabled_badge = Fabricate(:badge, enabled: false)
      non_listable_badge = Fabricate(:badge, listable: false)

      sign_in(admin)
      get "/badges.json"

      expect(response.status).to eq(200)
      badge_ids = response.parsed_body["badges"].map { |b| b["id"] }
      expect(badge_ids).not_to include(disabled_badge.id)
      expect(badge_ids).not_to include(non_listable_badge.id)
    end

    it "filters disabled and non-listable badges for staff when only_listable param is true" do
      admin = Fabricate(:admin)
      disabled_badge = Fabricate(:badge, enabled: false)
      non_listable_badge = Fabricate(:badge, listable: false)

      sign_in(admin)
      get "/badges.json",
          params: {
            only_listable: "true",
          },
          headers: {
            "HTTP_X_REQUESTED_WITH" => "XMLHttpRequest",
          }

      expect(response.status).to eq(200)
      badge_ids = response.parsed_body["badges"].map { |b| b["id"] }
      expect(badge_ids).not_to include(disabled_badge.id)
      expect(badge_ids).not_to include(non_listable_badge.id)
    end

    context "with an API key" do
      let(:api_key) { Fabricate(:api_key, user:) }

      def list_badges
        get "/badges.json",
            headers: {
              "HTTP_API_KEY" => api_key.key,
              "HTTP_API_USERNAME" => user.username,
            }
      end

      it "allows listing badges with the badges -> list scope" do
        Fabricate(:api_key_scope, resource: "badges", action: "list", api_key_id: api_key.id)

        list_badges

        expect(response.status).to eq(200)
        expect(response.parsed_body["badges"]).to be_present
      end

      it "denies listing badges with a non-matching scope" do
        Fabricate(:api_key_scope, resource: "badges", action: "show", api_key_id: api_key.id)

        list_badges

        expect(response.status).to eq(403)
      end

      it "allows listing badges with the badges -> list scope when login is required" do
        SiteSetting.login_required = true
        Fabricate(:api_key_scope, resource: "badges", action: "list", api_key_id: api_key.id)

        list_badges

        expect(response.status).to eq(200)
        expect(response.parsed_body["badges"]).to be_present
      end
    end
  end

  describe "#show" do
    it "returns the badge" do
      get "/badges/#{badge.id}.json"
      expect(response.status).to eq(200)
      parsed = response.parsed_body
      expect(parsed["badge"]).to be_present
    end

    it "marks the notification as viewed" do
      sign_in(user)
      user_badge = BadgeGranter.grant(badge, user)
      expect(user_badge.notification.read).to eq(false)
      get "/badges/#{badge.id}.json"
      expect(user_badge.notification.reload.read).to eq(true)
    end

    it "renders rss feed of a badge" do
      get "/badges/#{badge.id}.rss"
      expect(response.status).to eq(200)
      expect(response.media_type).to eq("application/rss+xml")
    end

    it "does not include hidden profiles in the rss feed" do
      hidden_user = Fabricate(:user)
      hidden_user.user_stat.update!(post_count: 1)
      hidden_user.user_option.update!(hide_profile: true)
      visible_user = Fabricate(:user)
      visible_user.user_stat.update!(post_count: 1)
      [visible_user, hidden_user].each do |grantee|
        Fabricate(:user_badge, badge: badge, user: grantee, granted_by: Discourse.system_user)
      end

      get "/badges/#{badge.id}.rss"

      expect(response.status).to eq(200)
      expect(response.body).to include(visible_user.username)
      expect(response.body).not_to include(hidden_user.username)
    end
  end
end
