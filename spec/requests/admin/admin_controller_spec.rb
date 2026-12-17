# frozen_string_literal: true

RSpec.describe Admin::AdminController do
  fab!(:admin)
  fab!(:moderator)

  describe "#index" do
    context "when unauthenticated" do
      it "denies access with a 404 response" do
        get "/admin.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when authenticated" do
      context "as an admin" do
        it "permits access with a 200 response" do
          sign_in(admin)
          get "/admin.json"

          expect(response.status).to eq(200)
        end
      end

      context "as a non-admin" do
        it "denies access with a 403 response" do
          sign_in(moderator)
          get "/admin.json"

          expect(response.status).to eq(403)
          expect(response.parsed_body["errors"]).to include(I18n.t("invalid_access"))
        end
      end

      context "when user is admin with api key" do
        it "permits access with a 200 response" do
          api_key = Fabricate(:api_key, user: admin)

          get "/admin.json",
              headers: {
                HTTP_API_KEY: api_key.key,
                HTTP_API_USERNAME: admin.username,
              }

          expect(response.status).to eq(200)
        end
      end

      context "when user is a non-admin with api key" do
        it "denies access with a 403 response" do
          api_key = Fabricate(:api_key, user: moderator)

          get "/admin.json",
              headers: {
                HTTP_API_KEY: api_key.key,
                HTTP_API_USERNAME: moderator.username,
              }

          expect(response.status).to eq(403)
          expect(response.parsed_body["errors"]).to include(I18n.t("invalid_access"))
        end
      end
    end
  end

  describe "new navigation pages" do
    def status_for(user, path)
      sign_in(user)
      get path
      response.status
    end

    it "serves admin-only pages to all staff, leaving the redirect to the app" do
      %w[/admin/history /admin/recent-changes /admin/all-settings].each do |path|
        expect(status_for(admin, path)).to eq(200), path
        expect(status_for(moderator, path)).to eq(200), path
      end
    end

    it "doesn't serve the new pages to non-staff" do
      %w[
        /admin/history
        /admin/features/people/users
        /admin/features/people/users/all-users/1/sam
        /admin/dashboard
      ].each { |path| expect(status_for(Fabricate(:user), path)).to eq(404), path }
    end

    it "serves feature pages to all staff, leaving what moderators can use to the app" do
      %w[
        /admin/features
        /admin/features/people/users
        /admin/features/people/users/all-users/1/sam
        /admin/dashboard
      ].each do |path|
        expect(status_for(admin, path)).to eq(200), path
        expect(status_for(moderator, path)).to eq(200), path
      end
    end

    it "serves the app at /admin/dashboard while dashboard.json stays JSON" do
      sign_in(admin)

      get "/admin/dashboard"
      expect(response.status).to eq(200)
      expect(response.media_type).to eq("text/html")

      get "/admin/dashboard.json"
      expect(response.parsed_body).to be_a(Hash)
    end
  end
end
