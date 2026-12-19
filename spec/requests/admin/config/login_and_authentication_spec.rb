# frozen_string_literal: true

RSpec.describe "Admin login and authentication pages" do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  let(:targets) do
    {
      "/admin/config/login-and-authentication" =>
        "/admin/features/login-and-authentication/sign-up-and-login/settings",
      "/admin/config/login-and-authentication/authenticators" =>
        "/admin/features/login-and-authentication/social-login/discord",
      "/admin/config/login-and-authentication/discourseconnect" =>
        "/admin/features/login-and-authentication/single-sign-on/discourseconnect",
    }
  end

  def statuses
    targets.keys.map { |path| get(path) && response.status }
  end

  # parity: login.access.page-shell
  it "redirects staff from the old pages and hides them from everyone else" do
    expect(statuses).to eq([404, 404, 404])

    sign_in(user)
    expect(statuses).to eq([404, 404, 404])

    [moderator, admin].each do |staff|
      sign_in(staff)
      targets.each do |path, target|
        get path
        expect(response).to redirect_permanently_to(target)
      end
    end
  end

  # parity: login.access.admin-only
  it "forbids moderators the login settings" do
    sign_in(moderator)
    get "/admin/config/site_settings.json", params: { filter_area: "login" }
    expect(response.status).to eq(403)
  end
end
