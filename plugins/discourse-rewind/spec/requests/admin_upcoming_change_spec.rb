# frozen_string_literal: true

RSpec.describe "Turning Rewind on and off from Upcoming changes" do
  fab!(:admin)
  fab!(:user)

  before do
    SiteSetting.discourse_rewind_enabled = false
    sign_in(admin)
  end

  # parity: plugin-rewind.enabled.upcoming-change
  it "lists Rewind as an alpha upcoming change with its learn more link" do
    get "/admin/config/upcoming-changes.json", xhr: true

    rewind =
      response.parsed_body["upcoming_changes"].find do |change|
        change["setting"] == "discourse_rewind_enabled"
      end

    expect(rewind["value"]).to eq(false)
    expect(rewind["upcoming_change"]).to include(
      "status" => "alpha",
      "learn_more_url" => "https://meta.discourse.org/t/-/418257",
    )
  end

  # parity: plugin-rewind.enabled.toggle
  it "turns Rewind on for logged-in users only" do
    put "/admin/config/upcoming-changes/toggle.json",
        params: {
          setting_name: "discourse_rewind_enabled",
          enabled: true,
          group_names: [],
        },
        as: :json

    expect(response.status).to eq(200)
    expect(SiteSetting.discourse_rewind_enabled).to eq(true)
    expect(UpcomingChanges.enabled_for_user?("discourse_rewind_enabled", user)).to eq(true)
    expect(UpcomingChanges.enabled_for_user?("discourse_rewind_enabled", nil)).to eq(false)
  end

  # parity: plugin-rewind.enabled.toggle-off
  it "turns Rewind off" do
    SiteSetting.discourse_rewind_enabled = true

    put "/admin/config/upcoming-changes/toggle.json",
        params: {
          setting_name: "discourse_rewind_enabled",
          enabled: false,
        },
        as: :json

    expect(response.status).to eq(200)
    expect(SiteSetting.discourse_rewind_enabled).to eq(false)
  end
end
