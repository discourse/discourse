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
  end
end
