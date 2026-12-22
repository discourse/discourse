# frozen_string_literal: true

RSpec.describe "Bot role expiry on requests" do
  fab!(:admin)
  fab!(:bot)
  fab!(:user)

  before do
    freeze_time(Time.utc(2026, 12, 8, 12))
    bot.grant_admin!
    bot.bot_role_grants.create!(
      role: :admin,
      timeframe: "day",
      granted_by: admin,
      expires_at: Time.current,
    )
  end

  def expect_expired_principal
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body.fetch("current_user")).to include("id" => bot.id, "admin" => false)
    expect(bot.reload).not_to be_admin
    expect(bot.groups.pluck(:id)).not_to include(Group::AUTO_GROUPS[:staff])
  end

  it "removes the role when authenticating with a bound API key" do
    key = Fabricate(:api_key, user: bot)

    get "/session/current.json", headers: { "Api-Key" => key.key }

    expect_expired_principal
  end

  it "removes the role when authenticating with an all-users API key" do
    key = Fabricate(:api_key)

    get "/session/current.json", headers: { "Api-Key" => key.key, "Api-Username" => bot.username }

    expect_expired_principal
  end

  it "removes the role when authenticating with a user API key" do
    key = Fabricate(:readonly_user_api_key, user: bot)

    get "/session/current.json", headers: { "User-Api-Key" => key.key }

    expect_expired_principal
  end

  it "removes the role before using a cookie-authenticated principal" do
    token = UserAuthToken.generate!(user_id: bot.id)
    cookies[Auth::DefaultCurrentUserProvider::TOKEN_COOKIE] = token.unhashed_auth_token

    get "/session/current.json"

    expect_expired_principal
  end

  it "removes the role before using the shared-session principal" do
    token = UserAuthToken.generate!(user_id: bot.id)
    key = Auth::DefaultCurrentUserProvider.store_shared_session_key(token, bot)

    get "/session/current.json", headers: { "X-Shared-Session-Key" => key }

    expect_expired_principal
  end

  it "checks the acting bot before allowing impersonation" do
    global_setting :allow_impersonation, true
    token = UserAuthToken.generate!(user_id: bot.id)
    token.update!(impersonated_user_id: user.id, impersonation_expires_at: 1.hour.from_now)
    cookies[Auth::DefaultCurrentUserProvider::TOKEN_COOKIE] = token.unhashed_auth_token

    get "/session/current.json"

    expect_expired_principal
  end

  it "refuses the request when the due role cannot be removed in read-only mode" do
    key = Fabricate(:api_key, user: bot)
    Discourse.enable_readonly_mode(Discourse::PG_READONLY_MODE_KEY)

    get "/session/current.json", headers: { "Api-Key" => key.key }

    expect(response).to have_http_status(:forbidden)
    expect(bot.reload).to be_admin
  ensure
    Discourse.disable_readonly_mode(Discourse::PG_READONLY_MODE_KEY)
  end
end
