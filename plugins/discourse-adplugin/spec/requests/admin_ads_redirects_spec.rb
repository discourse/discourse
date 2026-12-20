# frozen_string_literal: true

describe "Old Ads admin URLs" do
  fab!(:admin)

  before do
    enable_current_plugin
    sign_in(admin)
  end

  after { AdminRedirects.reset! }

  it "redirects the Ad slots tab to General" do
    get "/admin/features/monetization/ads/ad-slots"

    expect(response).to redirect_permanently_to("/admin/features/monetization/ads/general")
  end

  it "redirects the DFP / GAM categories tab to DFP / GAM" do
    get "/admin/features/monetization/ads/dfp-gam-categories"

    expect(response).to redirect_permanently_to("/admin/features/monetization/ads/dfp-gam")
  end
end
