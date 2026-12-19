# frozen_string_literal: true

RSpec.describe "Admin login and authentication pages" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  let(:paths) do
    %w[
      /admin/config/login-and-authentication
      /admin/config/login-and-authentication/authenticators
      /admin/config/login-and-authentication/discourseconnect
    ]
  end

  def statuses
    paths.map { |path| get(path) && response.status }
  end

  # parity: login.access.page-shell
  it "serves the page shell to staff and hides it from everyone else" do
    expect(statuses).to eq([404, 404, 404])

    sign_in(user)
    expect(statuses).to eq([404, 404, 404])

    sign_in(moderator)
    expect(statuses).to eq([200, 200, 200])

    sign_in(admin)
    expect(statuses).to eq([200, 200, 200])
  end

  # parity: login.access.admin-only
  it "forbids moderators the login settings" do
    sign_in(moderator)
    get "/admin/config/site_settings.json", params: { filter_area: "login" }
    expect(response.status).to eq(403)
  end
end
