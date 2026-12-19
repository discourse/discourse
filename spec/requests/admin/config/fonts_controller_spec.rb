# frozen_string_literal: true

RSpec.describe Admin::Config::FontsController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  describe "#index" do
    # parity: fonts.access.staff-shell
    it "redirects staff from the old fonts page and hides it from users" do
      sign_in(admin)
      get "/admin/config/fonts"
      expect(response).to redirect_permanently_to("/admin/features/appearance/branding/fonts")

      sign_in(moderator)
      get "/admin/config/fonts"
      expect(response).to redirect_permanently_to("/admin/features/appearance/branding/fonts")

      sign_in(user)
      get "/admin/config/fonts"
      expect(response.status).to eq(404)
    end
  end

  describe "#fonts" do
    context "when logged in as an admin" do
      before { sign_in(admin) }

      # parity: fonts.save
      it "updates the fonts and text size" do
        put "/admin/config/fonts.json",
            params: {
              base_font: "helvetica",
              heading_font: "roboto",
              default_text_size: "largest",
            }
        expect(response.status).to eq(200)

        expect(SiteSetting.base_font).to eq("helvetica")
        expect(SiteSetting.heading_font).to eq("roboto")
        expect(SiteSetting.default_text_size).to eq("largest")
      end

      # parity: fonts.save.validation
      it "validates values" do
        put "/admin/config/fonts.json",
            params: {
              base_font: "invalid_font",
              heading_font: "invalid_font",
              default_text_size: "invalid_size",
            }
        expect(response.status).to eq(400)
        expect(SiteSetting.base_font).to eq("inter")
        expect(SiteSetting.heading_font).to eq("inter")
        expect(SiteSetting.default_text_size).to eq("normal")
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      # parity: fonts.access.admin-only
      it "denies access with a 403 response" do
        put "/admin/config/fonts.json",
            params: {
              base_font: "helvetica",
              heading_font: "roboto",
              default_text_size: "largest",
            }
        expect(response.status).to eq(403)
        expect(SiteSetting.base_font).to eq("inter")
        expect(SiteSetting.heading_font).to eq("inter")
        expect(SiteSetting.default_text_size).to eq("normal")
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      # parity: fonts.access.admin-only
      it "denies access with a 404 response" do
        put "/admin/config/fonts.json",
            params: {
              base_font: "helvetica",
              heading_font: "roboto",
              default_text_size: "largest",
            }

        expect(response.status).to eq(404)
        expect(SiteSetting.base_font).to eq("inter")
        expect(SiteSetting.heading_font).to eq("inter")
        expect(SiteSetting.default_text_size).to eq("normal")
      end
    end
  end
end
