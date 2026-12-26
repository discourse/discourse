# frozen_string_literal: true

RSpec.describe "AI feature Overviews" do
  fab!(:admin)

  def summary(feature = "llms-and-usage")
    get "/admin/feature-summaries/#{feature}.json"
    response.parsed_body
  end

  before do
    enable_current_plugin
    sign_in(admin)
  end

  describe "Localization" do
    it "asks for languages first, then reports AI translation progress" do
      SiteSetting.content_localization_supported_locales = ""

      expect(summary("localization")["status"]["state"]).to eq("needs_setup")
      expect(summary("localization")["numbers"]).to eq([])

      SiteSetting.content_localization_supported_locales = "fr|de"
      SiteSetting.ai_translation_enabled = false

      expect(summary("localization")["status"]["state"]).to eq("off")
      expect(summary("localization")["checklist"].first["complete"]).to eq(true)
    end

    it "shows the share of each kind of content translated" do
      DiscourseAi::Translation.stubs(:enabled?).returns(true)
      DiscourseAi::Translation::Progress.stubs(:fetch).returns(
        targets: [{ target_type: "post", total_count: 4, translated_count: 3 }],
      )

      expect(summary("localization").dig("numbers", 0, "items", 0)).to include(
        "label" => I18n.t("admin_feature_summaries.translations.targets.post"),
        "formatted" => "75%",
      )
    end
  end

  describe "Spam" do
    it "asks for a model, then counts what AI spam detection caught" do
      expect(summary("spam")["status"]["state"]).to eq("needs_setup")
      expect(summary("spam").dig("numbers", 0, "items").pluck("value")).to eq([0, 0, 0, 0])

      AiModerationSetting.create!(setting_type: :spam, llm_model_id: Fabricate(:llm_model).id)
      SiteSetting.ai_spam_detection_enabled = true

      expect(summary("spam")["status"]["state"]).to eq("on")
      expect(summary("spam")["checklist"].pluck("complete")).to eq([true, true])
    end

    # parity: plugin-ai.spam.stats
    # parity: plugin-ai.spam.stats.review-links
    it "links what the scanner caught to the review queue once it has scanned something" do
      stats = { scanned_count: 40, spam_detected: 6, false_positives: 2, false_negatives: 1 }
      DiscourseAi::AiModeration::SpamReport.stubs(:generate).returns(stub(**stats))
      DiscourseAi::AiModeration::SpamScanner.stubs(:flagging_user).returns(
        Fabricate.build(:user, username: "spam_bot"),
      )

      items = summary("spam").dig("numbers", 0, "items")

      expect(items.pluck("value")).to eq([40, 6, 2, 1])
      expect(items.pluck("url")).to match(
        [
          DiscourseAi::AdminSummaries::Spam::TAB_URL,
          include("flagged_by=spam_bot&status=all"),
          include("flagged_by=spam_bot&status=rejected"),
          include("ai_spam_false_negative"),
        ],
      )
      expect(items.pluck("tooltip").compact.size).to eq(2)
    end
  end

  it "is off until AI is on and has an LLM" do
    SiteSetting.discourse_ai_enabled = false
    LlmModel.delete_all

    expect(summary["status"]["state"]).to eq("off")
    expect(summary["checklist"].pluck("complete")).to eq([false, false])
  end

  it "counts the last 30 days of requests and tokens" do
    Fabricate(:llm_model)
    SiteSetting.discourse_ai_enabled = true
    Fabricate(:ai_api_audit_log, request_tokens: 10, response_tokens: 5, created_at: 1.day.ago)
    Fabricate(:ai_api_audit_log, request_tokens: 99, response_tokens: 1, created_at: 40.days.ago)

    expect(summary["status"]["state"]).to eq("on")
    expect(summary.dig("numbers", 0, "items").pluck("value")).to eq([LlmModel.count, 1, 15])
  end

  it "leaves only AI's own page while AI is off" do
    tabs =
      AdminFeatureData.as_json(admin.guardian)["adminIa"]["features"].flat_map do |feature|
        item = feature["item"]
        feature["tabs"]
          .select { [item["plugin"], _1["plugin"]].include?("discourse-ai") }
          .map { _1.merge("key" => "#{item["id"]}/#{_1["id"]}") }
      end
    # A plugin that is off has no routes, which hides the tabs that open one.
    left =
      tabs.reject do |tab|
        tab["route"]&.start_with?("adminPlugins.show.") ||
          tab["requiresSetting"] == "discourse_ai_enabled"
      end

    expect(left.pluck("key")).to eq(%w[llms-and-usage/overview llms-and-usage/settings])
  end
end
