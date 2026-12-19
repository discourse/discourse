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
end
