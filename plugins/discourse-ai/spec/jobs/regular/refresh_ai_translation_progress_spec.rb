# frozen_string_literal: true

RSpec.describe Jobs::RefreshAiTranslationProgress do
  before do
    enable_current_plugin
    assign_fake_provider_to(:ai_default_llm_model)
    Discourse.redis.flushdb
    Discourse.cache.clear
    SiteSetting.content_localization_supported_locales = "en|fr"
    SiteSetting.ai_translation_backfill_start_date = 30.days.ago.utc.to_date.iso8601
  end

  describe "#execute" do
    it "does nothing when AI translation is disabled" do
      SiteSetting.ai_translation_enabled = false

      described_class.new.execute({})

      expect(DiscourseAi::Translation::Progress.fetch[:status]).to eq("computing")
    end

    it "refreshes the overview cache when no target_type is given" do
      SiteSetting.ai_translation_enabled = true

      described_class.new.execute({})

      expect(DiscourseAi::Translation::Progress.fetch[:status]).to eq("ready")
      expect(DiscourseAi::Translation::Progress.fetch_detail("post")[:status]).to eq("computing")
    end

    it "refreshes only the requested target detail when target_type is given" do
      SiteSetting.ai_translation_enabled = true

      described_class.new.execute(target_type: "post")

      expect(DiscourseAi::Translation::Progress.fetch_detail("post")[:status]).to eq("ready")
      expect(DiscourseAi::Translation::Progress.fetch[:status]).to eq("computing")
      expect(DiscourseAi::Translation::Progress.fetch_detail("topic")[:status]).to eq("computing")
    end

    it "ignores unsupported target types" do
      SiteSetting.ai_translation_enabled = true

      expect { described_class.new.execute(target_type: "user") }.not_to raise_error
      expect(DiscourseAi::Translation::Progress.fetch[:status]).to eq("computing")
    end
  end
end
