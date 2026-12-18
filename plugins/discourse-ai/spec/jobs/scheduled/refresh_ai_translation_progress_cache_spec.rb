# frozen_string_literal: true

RSpec.describe Jobs::RefreshAiTranslationProgressCache do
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

    it "skips the refresh when no one has viewed progress recently" do
      SiteSetting.ai_translation_enabled = true

      described_class.new.execute({})

      expect(DiscourseAi::Translation::Progress.fetch[:status]).to eq("computing")
    end

    it "refreshes on the slower cadence during the warm period after views go stale" do
      SiteSetting.ai_translation_enabled = true
      DiscourseAi::Translation::Progress.note_viewed
      allow(DiscourseAi::Translation::Progress).to receive(:viewed_recently?).and_return(false)

      described_class.new.execute({})

      expect(DiscourseAi::Translation::Progress.fetch[:status]).to eq("ready")
    end

    it "skips the warm refresh until the slower interval has passed" do
      SiteSetting.ai_translation_enabled = true
      DiscourseAi::Translation::Progress.note_viewed
      described_class.new.execute({})
      first_cached_at = DiscourseAi::Translation::Progress.fetch[:cached_at]

      allow(DiscourseAi::Translation::Progress).to receive(:viewed_recently?).and_return(false)
      freeze_time 1.hour.from_now do
        described_class.new.execute({})
      end

      expect(DiscourseAi::Translation::Progress.fetch[:cached_at]).to eq(first_cached_at)
    end

    it "populates the overview and all four target detail caches when enabled" do
      SiteSetting.ai_translation_enabled = true
      DiscourseAi::Translation::Progress.note_viewed

      described_class.new.execute({})

      overview = DiscourseAi::Translation::Progress.fetch
      expect(overview[:status]).to eq("ready")
      expect(overview[:cached_at]).to be_present
      expect(overview[:targets].map { |target| target[:target_type] }).to eq(
        %w[post topic category tag],
      )

      %w[post topic category tag].each do |target_type|
        detail = DiscourseAi::Translation::Progress.fetch_detail(target_type)
        expect(detail[:status]).to eq("ready")
        expect(detail[:target_type]).to eq(target_type)
        expect(detail[:cached_at]).to be_present
      end
    end

    it "leaves previously cached values intact when a refresh raises an error" do
      SiteSetting.ai_translation_enabled = true
      DiscourseAi::Translation::Progress.note_viewed
      described_class.new.execute({})
      previous_overview = DiscourseAi::Translation::Progress.fetch
      previous_post_detail = DiscourseAi::Translation::Progress.fetch_detail("post")

      allow(DiscourseAi::Translation::PostCandidates).to receive(:progress_summary).and_raise(
        StandardError,
        "db error",
      )
      allow(DiscourseAi::Translation::PostCandidates).to receive(:progress_details).and_raise(
        StandardError,
        "db error",
      )

      described_class.new.execute({})

      expect(DiscourseAi::Translation::Progress.fetch).to eq(previous_overview)
      expect(DiscourseAi::Translation::Progress.fetch_detail("post")).to eq(previous_post_detail)
    end
  end
end
