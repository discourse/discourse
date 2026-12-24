# frozen_string_literal: true

RSpec.describe Admin::Config::SiteSettingsController do
  fab!(:admin)

  before do
    enable_current_plugin
    sign_in(admin)
  end

  describe "#index" do
    context "with sentiment background processing settings" do
      it "exposes both controls in the sentiment settings area" do
        get "/admin/config/site_settings.json", params: { filter_area: "ai-features/sentiment" }

        expect(response.status).to eq(200)
        setting_names = response.parsed_body["site_settings"].map { |setting| setting["setting"] }
        expect(setting_names).to include(
          "ai_sentiment_backfill_maximum_posts_per_hour",
          "ai_sentiment_backfill_post_max_age_days",
        )
      end
    end
  end
end
