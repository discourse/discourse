# frozen_string_literal: true

RSpec.describe "Live's Overview" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  def summary(viewer = admin)
    viewer ? sign_in(viewer) : sign_out
    get "/admin/feature-summaries/live.json"
    response.status == 200 ? response.parsed_body : response.status
  end

  context "when the new admin navigation is on" do
    before { SiteSetting.admin_new_navigation = true }

    it "says whether Live is on and counts its rooms and the last 7 days of sessions" do
      freeze_time
      SiteSetting.live_enabled = true
      room = Fabricate(:live_room)
      Fabricate(:live_session, room:, user:, joined_at: 1.hour.ago, left_at: Time.current)
      Fabricate(
        :live_session,
        room:,
        user:,
        joined_at: 2.days.ago,
        left_at: 2.days.ago + 30.minutes,
      )
      Fabricate(:live_session, room:, joined_at: 10.days.ago, left_at: 10.days.ago + 1.hour)

      body = summary
      items = body.dig("numbers", 0, "items")
      tab_url = Live::AdminSummary::TAB_URL

      expect(body["status"]).to eq(
        "state" => "on",
        "label" => I18n.t("admin_feature_summaries.live.status.on"),
      )
      expect(body.dig("numbers", 0, "heading")).to eq(
        I18n.t("admin_feature_summaries.live.last_7_days"),
      )
      expect(items.pluck("value")).to eq([Live::Room.count, 2, 1, 2700])
      expect(items.last["formatted"]).to eq(AgeWords.distance_of_time_in_words(0, 2700))
      expect(items.pluck("url")).to eq(
        ["#{tab_url}/live-rooms", "#{tab_url}/reports", "#{tab_url}/reports", nil],
      )
    end

    it "says when Live is off and where to turn it on" do
      SiteSetting.live_enabled = false

      expect(summary["status"]).to eq(
        "state" => "off",
        "label" => I18n.t("admin_feature_summaries.live.status.off"),
      )
      expect(summary["checklist"]).to contain_exactly(
        include(
          "complete" => false,
          "url" => "/admin/features/site/updates/upcoming-changes?changeNamesFilter=live_enabled",
        ),
      )
      expect(summary.dig("numbers", 0, "items").last["value"]).to eq(0)
    end

    it "is for admins only" do
      expect(summary(moderator)).to eq(404)
      expect(summary(user)).to eq(404)
      expect(summary(nil)).to eq(404)
      expect(AdminFeatureSummaries.moderator_features).not_to include("live")
    end
  end

  context "when the new admin navigation is off" do
    before { SiteSetting.admin_new_navigation = false }

    it "has no Live summary" do
      [admin, moderator, user, nil].each { |viewer| expect(summary(viewer)).to eq(404) }
    end
  end
end
