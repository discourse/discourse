# frozen_string_literal: true

RSpec.describe "AI feature Overviews" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  def summary(feature, viewer = admin)
    viewer ? sign_in(viewer) : sign_out
    get "/admin/feature-summaries/#{feature}.json"
    response.status == 200 ? response.parsed_body : response.status
  end

  before { enable_current_plugin }

  context "when the new admin navigation is on" do
    before { SiteSetting.admin_new_navigation = true }

    describe "LLMs & usage" do
      it "is off until AI is on, then needs an LLM" do
        SiteSetting.discourse_ai_enabled = false
        LlmModel.delete_all

        expect(summary("llms-and-usage")["status"]).to eq(
          "state" => "off",
          "label" => I18n.t("admin_feature_summaries.llms_and_usage.status.off"),
        )
        expect(summary("llms-and-usage")["checklist"].pluck("complete")).to eq([false, false])

        SiteSetting.discourse_ai_enabled = true

        expect(summary("llms-and-usage")["status"]["state"]).to eq("needs_setup")
        expect(summary("llms-and-usage")["checklist"].pluck("complete")).to eq([false, true])
      end

      it "counts the LLMs and the last 30 days of requests and tokens" do
        Fabricate(:llm_model)
        SiteSetting.discourse_ai_enabled = true
        Fabricate(:ai_api_audit_log, request_tokens: 10, response_tokens: 5, created_at: 1.day.ago)
        Fabricate(
          :ai_api_audit_log,
          request_tokens: 7,
          response_tokens: nil,
          created_at: 2.days.ago,
        )
        Fabricate(
          :ai_api_audit_log,
          request_tokens: 99,
          response_tokens: 1,
          created_at: 40.days.ago,
        )

        body = summary("llms-and-usage")
        items = body.dig("numbers", 0, "items")
        tab_url = DiscourseAi::AdminSummaries::LlmsAndUsage::TAB_URL

        expect(body["status"]["state"]).to eq("on")
        expect(body["checklist"].pluck("complete")).to eq([true, true])
        expect(items.pluck("value")).to eq([LlmModel.count, 2, 22])
        expect(items.pluck("url")).to eq(%W[#{tab_url}/models #{tab_url}/logs #{tab_url}/usage])
        expect(body["checklist"].pluck("url")).to eq(%W[#{tab_url}/models #{tab_url}/settings])
      end

      it "is for admins only" do
        expect(summary("llms-and-usage", moderator)).to eq(404)
        expect(summary("llms-and-usage", user)).to eq(404)
        expect(summary("llms-and-usage", nil)).to eq(404)
        expect(AdminFeatureSummaries.moderator_features).not_to include("llms-and-usage")
      end
    end

    describe "Localization" do
      let(:tab_url) { DiscourseAi::AdminSummaries::Translations::TAB_URL }

      it "asks for languages, then a model, then reports AI translation as on" do
        DiscourseAi::Translation.stubs(:has_llm_model?).returns(false)
        SiteSetting.content_localization_supported_locales = ""

        expect(summary("localization")["status"]).to eq(
          "state" => "needs_setup",
          "label" => I18n.t("admin_feature_summaries.translations.status.no_languages"),
        )
        expect(summary("localization")["numbers"]).to eq([])
        expect(summary("localization")["checklist"].pluck("complete")).to eq([false, false, false])

        SiteSetting.content_localization_supported_locales = "fr|de"
        SiteSetting.ai_translation_enabled = false

        expect(summary("localization")["status"]["state"]).to eq("off")
        expect(summary("localization")["checklist"].first["complete"]).to eq(true)

        DiscourseAi::Translation.unstub(:has_llm_model?)
        assign_fake_provider_to(:ai_default_llm_model)
        SiteSetting.ai_translation_enabled = true
        DiscourseAi::Translation.stubs(:has_llm_model?).returns(false)

        expect(summary("localization")["status"]).to eq(
          "state" => "needs_setup",
          "label" => I18n.t("admin_feature_summaries.translations.status.no_model"),
        )

        DiscourseAi::Translation.unstub(:has_llm_model?)

        expect(summary("localization")["status"]).to eq(
          "state" => "on",
          "label" => I18n.t("admin_feature_summaries.translations.status.on", count: 2),
        )
        expect(summary("localization")["checklist"].pluck("complete")).to eq([true, true, true])
        expect(summary("localization")["checklist"].pluck("url")).to eq(
          %W[#{tab_url}/languages #{tab_url}/ai-translation #{tab_url}/ai-translation],
        )
      end

      it "shows the share of each kind of content translated" do
        DiscourseAi::Translation.stubs(:enabled?).returns(true)
        DiscourseAi::Translation::Progress.stubs(:fetch).returns(
          targets: [
            { target_type: "post", total_count: 4, translated_count: 3 },
            { target_type: "tag", total_count: 0, translated_count: 0 },
          ],
        )

        numbers = summary("localization")["numbers"]

        expect(numbers.pluck("heading")).to eq(
          [I18n.t("admin_feature_summaries.translations.translated")],
        )
        expect(numbers.dig(0, "items")).to eq(
          [
            {
              "label" => I18n.t("admin_feature_summaries.translations.targets.post"),
              "value" => 75,
              "formatted" => "75%",
              "url" => "#{tab_url}/ai-translation",
            },
            {
              "label" => I18n.t("admin_feature_summaries.translations.targets.tag"),
              "value" => 100,
              "formatted" => "100%",
              "url" => "#{tab_url}/ai-translation",
            },
          ],
        )
      end

      it "is for admins only" do
        expect(summary("localization", moderator)).to eq(404)
        expect(summary("localization", user)).to eq(404)
        expect(summary("localization", nil)).to eq(404)
        expect(AdminFeatureSummaries.moderator_features).not_to include("localization")
      end
    end

    describe "Spam" do
      it "asks for a model, then counts what AI spam detection caught" do
        expect(summary("spam")["status"]["state"]).to eq("needs_setup")
        expect(summary("spam").dig("numbers", 0, "items").pluck("value")).to eq([0, 0, 0, 0])
        expect(summary("spam")["checklist"].pluck("complete")).to eq([false, false])

        AiModerationSetting.create!(setting_type: :spam, llm_model_id: Fabricate(:llm_model).id)
        expect(summary("spam")["status"]["state"]).to eq("off")

        SiteSetting.ai_spam_detection_enabled = true

        expect(summary("spam")["status"]).to eq(
          "state" => "on",
          "label" => I18n.t("admin_feature_summaries.spam.status.on"),
        )
        expect(summary("spam")["checklist"].pluck("complete")).to eq([true, true])
      end

      it "links the counts to the detection tab until the scanner has scanned something" do
        items = summary("spam").dig("numbers", 0, "items")

        expect(items.pluck("url")).to all(eq(DiscourseAi::AdminSummaries::Spam::TAB_URL))
        expect(items.pluck("label")).to eq(
          %w[scanned_count spam_detected false_positives false_negatives].map do
            I18n.t("admin_feature_summaries.spam.#{_1}")
          end,
        )
      end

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
        expect(items.pluck("tooltip")).to eq(
          [
            nil,
            nil,
            I18n.t("admin_feature_summaries.spam.tooltips.false_positives"),
            I18n.t("admin_feature_summaries.spam.tooltips.false_negatives"),
          ],
        )
      end

      it "is for admins only" do
        expect(summary("spam", moderator)).to eq(404)
        expect(summary("spam", user)).to eq(404)
        expect(summary("spam", nil)).to eq(404)
        expect(AdminFeatureSummaries.moderator_features).not_to include("spam")
      end
    end
  end

  context "when the new admin navigation is off" do
    before { SiteSetting.admin_new_navigation = false }

    it "has no Spam summary" do
      [admin, moderator, user, nil].each { |viewer| expect(summary("spam", viewer)).to eq(404) }
    end

    it "has no Localization summary" do
      [admin, moderator, user, nil].each do |viewer|
        expect(summary("localization", viewer)).to eq(404)
      end
    end

    it "has no LLMs & usage summary" do
      [admin, moderator, user, nil].each do |viewer|
        expect(summary("llms-and-usage", viewer)).to eq(404)
      end
    end
  end
end
