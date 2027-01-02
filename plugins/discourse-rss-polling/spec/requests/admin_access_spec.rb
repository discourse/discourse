# frozen_string_literal: true

RSpec.describe "RSS polling admin access" do
  fab!(:moderator)

  before { SiteSetting.rss_polling_enabled = true }

  # parity: plugin-rss-polling.access.moderator
  it "forbids moderators from loading the feeds" do
    sign_in(moderator)

    get "/admin/plugins/rss_polling/feed_settings.json"

    expect(response.status).to eq(403)
  end

  # parity: plugin-rss-polling.access.anonymous
  it "hides the feeds from anonymous users" do
    get "/admin/plugins/rss_polling/feed_settings.json"

    expect(response.status).to eq(404)
  end
end
