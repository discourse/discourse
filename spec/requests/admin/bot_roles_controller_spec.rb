# frozen_string_literal: true

require "rotp"

RSpec.describe Admin::BotRolesController do
  fab!(:admin)
  fab!(:other_admin, :admin)
  fab!(:bot)
  fab!(:other_bot, :bot)

  let(:admin_path) { "/admin/users/#{bot.id}/#{bot.username}" }
  let(:grant_path) { "/admin/users/#{bot.id}/bot_roles/admin.json" }
  let(:moderation_path) { "/admin/users/#{bot.id}/bot_roles/moderator.json" }

  describe "#update" do
    it "grants moderation immediately without granting admin" do
      sign_in(admin)

      put moderation_path, params: { timeframe: "week" }

      expect(response).to have_http_status(:ok)
      expect(bot.reload).to be_moderator
      expect(bot).not_to be_admin
      get "/admin/users/#{bot.id}.json"
      expect(response.parsed_body["bot_roles"]).to include(
        "admin" => a_hash_including("state" => "absent", "can_grant" => true),
        "moderator" =>
          a_hash_including("state" => "managed", "timeframe" => "week", "can_revoke" => true),
      )
    end

    it "binds the nonce to the bot and role and replays only the stored intent" do
      sign_in(admin)
      factor = Fabricate(:user_second_factor_totp, user: admin)

      put grant_path, params: { timeframe: "week", return_to: "https://example.com" }, xhr: true
      expect(response).to have_http_status(:forbidden)
      nonce = response.parsed_body.fetch("second_factor_challenge_nonce")

      post "/session/2fa.json",
           params: {
             nonce:,
             second_factor_token: ROTP::TOTP.new(factor.data).now,
             second_factor_method: UserSecondFactor.methods[:totp],
           }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["callback_path"]).to eq(grant_path)

      put "/admin/users/#{other_bot.id}/bot_roles/admin.json",
          params: {
            second_factor_nonce: nonce,
          }
      expect(response).to have_http_status(:not_found)
      expect(other_bot.reload).not_to be_admin
      expect(bot.reload).not_to be_admin

      put grant_path,
          params: {
            second_factor_nonce: nonce,
            timeframe: "forever",
            return_to: "https://example.com",
          }
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["redirect_url"]).to eq(admin_path)
      expect(bot.reload).to be_admin
      expect(bot.bot_role_grants.find_by!(role: :admin).timeframe).to eq("week")
    end

    it "rechecks the custom deadline after a valid second factor" do
      freeze_time(Time.utc(2026, 12, 8, 12))
      sign_in(admin)
      factor = Fabricate(:user_second_factor_totp, user: admin)
      deadline = 1.minute.from_now
      put grant_path, params: { timeframe: "custom", expires_at: deadline.iso8601 }
      nonce = response.parsed_body.fetch("second_factor_challenge_nonce")
      get "/session/2fa.json", params: { nonce: }
      expect(response.parsed_body["description"]).to include("2026-12-08 12:01:00 UTC")
      freeze_time(deadline)

      post "/session/2fa.json",
           params: {
             nonce:,
             second_factor_token: ROTP::TOTP.new(factor.data).now,
             second_factor_method: UserSecondFactor.methods[:totp],
           }
      expect(response).to have_http_status(:ok)

      put grant_path, params: { second_factor_nonce: nonce }
      expect(response).to have_http_status(:bad_request)
      expect(bot.reload).not_to be_admin
    end

    it "returns an actionable error for a request authenticated with an API key" do
      key = Fabricate(:api_key, user: admin)
      put grant_path, params: { timeframe: "week" }, headers: { "Api-Key" => key.key }
      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body["errors"]).to include(I18n.t("bot_roles.browser_required"))
      expect(bot.reload).not_to be_admin
    end

    it "refuses an all-users API key acting as a human admin" do
      key = Fabricate(:api_key)
      put grant_path,
          params: {
            timeframe: "week",
          },
          headers: {
            "Api-Key" => key.key,
            "Api-Username" => admin.username,
          }

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body["errors"]).to include(I18n.t("bot_roles.browser_required"))
    end

    it "refuses a delegated shared session" do
      token = UserAuthToken.generate!(user_id: admin.id)
      key = Auth::DefaultCurrentUserProvider.store_shared_session_key(token, admin)

      put moderation_path, params: { timeframe: "week" }, headers: { "X-Shared-Session-Key" => key }

      expect(response).to have_http_status(:forbidden)
      expect(bot.reload).not_to be_moderator
    end

    it "rejects a past custom deadline before starting confirmation" do
      sign_in(admin)
      put grant_path, params: { timeframe: "custom", expires_at: 1.minute.ago.iso8601 }
      expect(response).to have_http_status(:bad_request)
      expect(response.parsed_body["errors"].join).to include(I18n.t("bot_roles.invalid_deadline"))
    end
  end

  it "refuses grant and revoke when the current admin is impersonated" do
    global_setting :allow_impersonation, true
    Developer.stubs(:user_ids).returns([other_admin.id])
    token = UserAuthToken.generate!(user_id: other_admin.id)
    token.update!(impersonated_user_id: admin.id, impersonation_expires_at: 1.hour.from_now)
    cookies[Auth::DefaultCurrentUserProvider::TOKEN_COOKIE] = token.unhashed_auth_token
    get "/session/current.json"
    expect(response.parsed_body.dig("current_user", "id")).to eq(admin.id)
    bot.grant_moderation!
    bot.bot_role_grants.create!(role: :moderator, timeframe: "forever", granted_by: admin)

    put grant_path, params: { timeframe: "week" }
    expect(response).to have_http_status(:forbidden)
    delete moderation_path
    expect(response).to have_http_status(:forbidden)
    expect(bot.reload).to be_moderator
    expect(bot).not_to be_admin
  end

  describe "#destroy" do
    it "exposes only revoke for an overdue managed role" do
      freeze_time(Time.utc(2026, 12, 8, 12))
      sign_in(admin)
      bot.grant_moderation!
      bot.bot_role_grants.create!(
        role: :moderator,
        timeframe: "day",
        granted_by: admin,
        expires_at: Time.current,
      )

      get "/admin/users/#{bot.id}.json"
      expect(response.parsed_body.dig("bot_roles", "moderator")).to include(
        "state" => "managed",
        "overdue" => true,
        "can_revoke" => true,
        "can_change" => false,
        "can_grant" => false,
      )

      delete moderation_path
      expect(response).to have_http_status(:no_content)
      expect(bot.reload).not_to be_moderator
    end

    it "revokes a managed role immediately" do
      sign_in(admin)
      put moderation_path, params: { timeframe: "forever" }

      delete moderation_path
      expect(response).to have_http_status(:no_content)
      expect(bot.reload).not_to be_moderator
    end
  end
end
