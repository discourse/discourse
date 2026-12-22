# frozen_string_literal: true

RSpec.describe "Live's Overview" do
  fab!(:admin)

  def summary
    get "/admin/feature-summaries/live.json"
    response.parsed_body
  end

  before { sign_in(admin) }

  it "says whether Live is on and counts the last 7 days of sessions" do
    SiteSetting.live_enabled = true
    room = Fabricate(:live_room)
    Fabricate(:live_session, room:)
    Fabricate(:live_session, room:, joined_at: 10.days.ago, left_at: 10.days.ago + 1.hour)

    expect(summary["status"]["state"]).to eq("on")
    expect(summary.dig("numbers", 0, "items").first(3).pluck("value")).to eq(
      [Live::Room.count, 1, 1],
    )
  end

  it "says when Live is off and where to turn it on" do
    SiteSetting.live_enabled = false

    expect(summary["status"]["state"]).to eq("off")
    expect(summary["checklist"]).to contain_exactly(
      include(
        "complete" => false,
        "url" => "/admin/features/updates/upcoming-changes?changeNamesFilter=live_enabled",
      ),
    )
  end
end
