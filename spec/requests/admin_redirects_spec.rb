# frozen_string_literal: true

RSpec.describe "Old admin URLs" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  after { AdminRedirects.reset! }

  context "as staff" do
    before { sign_in(admin) }

    it "redirects a page load permanently to the new page, with the query string" do
      get "/admin/api/keys?username=sam"

      expect(response.status).to eq(301)
      expect(response.location).to end_with(
        "/admin/features/developers/api-keys/api-keys?username=sam",
      )
    end

    it "redirects with the old path's segments" do
      get "/admin/site_settings/category/required"

      expect(response.status).to eq(301)
      expect(response.location).to end_with("/admin/all-settings?filter=category%3Arequired")
    end

    it "redirects a category type's list to the Categories tab filtered to it" do
      get "/admin/config/category-management/support"

      expect(response).to redirect_permanently_to(
        "/admin/features/spaces/discussion/categories?type=support",
      )
    end

    it "redirects a feature that became another feature's tab" do
      get "/admin/features/appearance/welcome-banner/settings"

      expect(response).to redirect_permanently_to(
        "/admin/features/appearance/interface-and-layout/welcome-banner",
      )
    end

    it "redirects a detail page under its feature tab, which the app serves" do
      get "/admin/users/#{admin.id}/#{admin.username}/badges"

      expect(response).to redirect_permanently_to(
        "/admin/features/members/users/all-users/#{admin.id}/#{admin.username}/badges",
      )

      get "/admin/features/members/users/all-users/#{admin.id}/#{admin.username}/badges"

      expect(response.status).to eq(200)
    end

    it "redirects a badge's page and its mass award page under the Badges tab" do
      get "/admin/badges/award/7"
      expect(response).to redirect_permanently_to("/admin/features/members/badges/badges/7/award")

      get "/admin/api/web_hooks/3/edit"
      expect(response).to redirect_permanently_to(
        "/admin/features/developers/webhooks/settings/3/edit",
      )
    end

    it "serves a detail page whose id has dots" do
      get "/admin/features/site/localization/site-texts/js.topic.create"

      expect(response.status).to eq(200)
    end

    it "redirects moderators too: the new page decides what they see" do
      sign_in(moderator)
      get "/admin/logs/staff_action_logs"

      expect(response.status).to eq(301)
    end

    it "leaves JSON and XHR requests alone" do
      get "/admin/api/keys.json"
      expect(response.status).to eq(200)

      get "/admin/api/keys", headers: { "X-Requested-With" => "XMLHttpRequest" }
      expect(response.status).not_to eq(301)
    end

    it "redirects a URL a plugin declares" do
      plugin = Plugin::Instance.new(Plugin::Metadata.parse("# name: old-thing"))
      allow(plugin).to receive(:admin_features).and_return(
        redirects: [{ from: "/admin/plugins/old-thing", to: "/admin/features/ai/thing" }],
      )
      AdminRedirects.reset!
      allow(Discourse).to receive(:plugins_sorted_by_name).and_return([plugin])

      get "/admin/plugins/old-thing"

      expect(response.status).to eq(301)
      expect(response.location).to end_with("/admin/features/ai/thing")
    end
  end

  it "shows anyone else what they saw before" do
    sign_in(user)
    get "/admin/api/keys"
    expect(response.status).to eq(404)

    sign_out
    get "/admin/api/keys"
    expect(response.status).to eq(404)
  end
end
