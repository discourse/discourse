# frozen_string_literal: true

RSpec.describe BotAdminConfirmationsController do
  fab!(:admin)
  fab!(:bot)
  fab!(:other_admin, :admin)

  def request_admin(timeframe:, **params)
    expect do
      put "/admin/users/#{bot.id}/bot_roles/admin.json", params: params.merge(timeframe:)
    end.to change(Jobs::BotAdminConfirmationEmail.jobs, :size).by(1)
    expect(response.parsed_body).to include("email_confirmation_required" => true)
    token = Jobs::BotAdminConfirmationEmail.jobs.last.fetch("args").first.fetch("token")
    "/u/confirm-bot-admin/#{token}"
  end

  describe "#show" do
    it "only accepts the latest request and lets its logged-out recipient confirm" do
      sign_in(admin)
      old_link = request_admin(timeframe: "week")
      new_link = request_admin(timeframe: "day")

      get "/admin/users/#{bot.id}.json"
      expect(response.parsed_body.dig("bot_roles", "admin", "pending")).to include(
        "timeframe" => "day",
        "requested_by" => admin.username,
      )
      expect(response.body).not_to include(new_link.split("/").last)
      sign_out

      post "#{old_link}.json"
      expect(response).to have_http_status(:gone)
      get new_link
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(bot.username)
      expect(response.body).not_to include(bot.email)

      post "#{new_link}.json"
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["redirect_url"]).to eq("/admin/users/#{bot.id}/#{bot.username}")
      expect(bot.reload).to be_admin

      post "#{new_link}.json"
      expect(response).to have_http_status(:gone)
    end

    it "rejects confirmation by a demoted granter" do
      sign_in(admin)
      link = request_admin(timeframe: "week")
      sign_out
      admin.update!(admin: false)

      post "#{link}.json"
      expect(response).to have_http_status(:forbidden)
      expect(bot.reload).not_to be_admin
    end

    it "refuses a different signed-in admin" do
      sign_in(admin)
      link = request_admin(timeframe: "week")
      sign_in(other_admin)

      get "#{link}.json"
      expect(response).to have_http_status(:forbidden)
      post "#{link}.json"
      expect(response).to have_http_status(:forbidden)
      expect(bot.reload).not_to be_admin
    end

    it "expires a pending grant if the role is already held" do
      sign_in(admin)
      link = request_admin(timeframe: "week")
      bot.grant_admin!
      bot.bot_role_grants.create!(role: :admin, timeframe: "forever", granted_by: admin)

      get "#{link}.json"
      expect(response).to have_http_status(:gone)
      post "#{link}.json"
      expect(response).to have_http_status(:gone)
      expect(bot.bot_role_grants.sole.expires_at).to be_nil
    end

    it "expires a request to change a grant that has since been replaced" do
      sign_in(admin)
      bot.grant_admin!
      previous = bot.bot_role_grants.create!(role: :admin, timeframe: "forever", granted_by: admin)
      link = request_admin(timeframe: "week")
      previous.destroy!
      replacement =
        bot.bot_role_grants.create!(role: :admin, timeframe: "forever", granted_by: admin)

      get link
      expect(response).to have_http_status(:gone)
      expect(response.body).to include(I18n.t("bot_roles.confirm.expired"))
      post "#{link}.json"
      expect(response).to have_http_status(:gone)
      expect(replacement.reload.expires_at).to be_nil
    end

    it "invalidates a pending change when the existing admin grant expires" do
      freeze_time(Time.utc(2026, 12, 8, 12))
      sign_in(admin)
      bot.grant_admin!
      bot.bot_role_grants.create!(
        role: :admin,
        timeframe: "day",
        granted_by: admin,
        expires_at: 1.minute.from_now,
      )
      link = request_admin(timeframe: "week")
      freeze_time(2.minutes.from_now)

      Jobs::ExpireBotRoles.new.execute({})
      expect(BotAdminConfirmation.pending_for(bot)).to be_nil
      get "#{link}.json"
      expect(response).to have_http_status(:gone)
    end

    it "invalidates a pending change on explicit revoke and accepts a later request" do
      sign_in(admin)
      bot.grant_admin!
      bot.bot_role_grants.create!(role: :admin, timeframe: "forever", granted_by: admin)
      old_link = request_admin(timeframe: "week")

      delete "/admin/users/#{bot.id}/bot_roles/admin.json"
      expect(response).to have_http_status(:no_content)
      get "#{old_link}.json"
      expect(response).to have_http_status(:gone)

      new_link = request_admin(timeframe: "day")
      post "#{old_link}.json"
      expect(response).to have_http_status(:gone)
      post "#{new_link}.json"
      expect(response).to have_http_status(:ok)
      expect(bot.reload.bot_role_grants.sole.timeframe).to eq("day")
    end

    it "invalidates an earlier email request when the admin starts 2FA" do
      sign_in(admin)
      link = request_admin(timeframe: "week")
      Fabricate(:user_second_factor_totp, user: admin)

      put "/admin/users/#{bot.id}/bot_roles/admin.json", params: { timeframe: "day" }
      expect(response.parsed_body["second_factor_challenge_nonce"]).to be_present
      post "#{link}.json"
      expect(response).to have_http_status(:gone)
      expect(bot.reload).not_to be_admin
    end

    it "shows the exact UTC custom deadline in the email and confirmation page" do
      freeze_time(Time.utc(2026, 12, 8, 12))
      sign_in(admin)
      link = request_admin(timeframe: "custom", expires_at: "2027-01-01T09:45:00+11:00")
      job = Jobs::BotAdminConfirmationEmail.jobs.last.fetch("args").first
      mail = BotAdminConfirmationMailer.send_email(**job.except("current_site_id").symbolize_keys)
      expect(mail.body.to_s).to include("2026-12-31 22:45:00 UTC")

      get link
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("2026-12-31 22:45:00 UTC")
    end

    it "returns gone if the custom deadline passes after the confirmation was loaded" do
      freeze_time(Time.utc(2026, 12, 8, 12))
      sign_in(admin)
      deadline = 1.minute.from_now
      link = request_admin(timeframe: "custom", expires_at: deadline.iso8601)
      token = link.split("/").last
      confirmation = BotAdminConfirmation.find!(token)
      BotAdminConfirmation.stubs(:find!).with(token).returns(confirmation)
      freeze_time(deadline)

      get link
      expect(response).to have_http_status(:gone)
      expect(response.body).to include(I18n.t("bot_roles.confirm.expired"))
    end

    it "renders an expired page once the absolute deadline passes" do
      freeze_time
      sign_in(admin)
      link = request_admin(timeframe: "custom", expires_at: 1.minute.from_now.iso8601)
      freeze_time(1.minute.from_now)

      get link
      expect(response).to have_http_status(:gone)
      expect(response.body).to include(I18n.t("bot_roles.confirm.expired"))
      expect(bot.reload).not_to be_admin
    end

    it "rejects confirmation if the actor is demoted after loading the confirmation" do
      sign_in(admin)
      link = request_admin(timeframe: "week")
      sign_out
      token = link.split("/").last
      confirmation = BotAdminConfirmation.find!(token)
      BotAdminConfirmation.stubs(:find!).with(token).returns(confirmation)
      User.where(id: admin.id).update_all(admin: false)

      post "#{link}.json"
      expect(response).to have_http_status(:forbidden)
      expect(bot.reload).not_to be_admin
    end
  end
end
