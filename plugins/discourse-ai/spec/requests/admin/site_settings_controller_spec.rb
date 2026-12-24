# frozen_string_literal: true

RSpec.describe Admin::SiteSettingsController do
  fab!(:admin)

  before do
    enable_current_plugin
    sign_in(admin)
  end

  describe "#update" do
    context "with sentiment background processing settings" do
      it "rejects a negative post age while allowing zero" do
        original_age = SiteSetting.ai_sentiment_backfill_post_max_age_days

        put "/admin/site_settings/ai_sentiment_backfill_post_max_age_days.json",
            params: {
              ai_sentiment_backfill_post_max_age_days: -1,
            }

        expect(response.status).to eq(422)
        expect(SiteSetting.ai_sentiment_backfill_post_max_age_days).to eq(original_age)

        put "/admin/site_settings/ai_sentiment_backfill_post_max_age_days.json",
            params: {
              ai_sentiment_backfill_post_max_age_days: 0,
            }

        expect(response.status).to eq(204)
        expect(SiteSetting.ai_sentiment_backfill_post_max_age_days).to eq(0)
      end
    end
  end
end
