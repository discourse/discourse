# frozen_string_literal: true

RSpec.describe "Patreon admin access" do
  fab!(:moderator)

  before { SiteSetting.patreon_enabled = true }

  # parity: plugin-patreon.access.moderator
  it "hides the filters from moderators" do
    sign_in(moderator)

    get "/patreon/list.json"
    expect(response.status).to eq(404)

    post "/patreon/update_data.json"
    expect(response.status).to eq(404)
  end

  # parity: plugin-patreon.access.anonymous
  it "hides the filters from anonymous users" do
    get "/patreon/list.json"

    expect(response.status).to eq(404)
  end
end
