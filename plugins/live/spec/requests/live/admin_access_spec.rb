# frozen_string_literal: true

RSpec.describe "Live admin access" do
  fab!(:moderator)

  let(:endpoints) do
    %w[rooms stats/overview recordings livekit/status].map do |path|
      "/admin/plugins/live/#{path}.json"
    end
  end

  before { SiteSetting.live_enabled = true }

  # parity: plugin-live.access.moderator
  it "hides the admin tabs' data from moderators" do
    sign_in(moderator)

    endpoints.each do |endpoint|
      get endpoint
      expect(response.status).to eq(404), "expected 404 for #{endpoint}, got #{response.status}"
    end
  end

  # parity: plugin-live.access.anonymous
  it "hides the admin tabs' data from anonymous users" do
    endpoints.each do |endpoint|
      get endpoint
      expect(response.status).to eq(404), "expected 404 for #{endpoint}, got #{response.status}"
    end
  end
end
