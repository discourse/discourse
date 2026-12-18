# frozen_string_literal: true

RSpec.describe "Authorization when issuing an API key" do
  self.use_transactional_tests = false

  it "refuses issuance if the bot's admin grant is revoked after authentication" do
    staff_groups = Group::AUTO_GROUPS.values_at(*Group::STAFF_GROUPS)
    seeded_staff = GroupUser.where(group_id: staff_groups).where("user_id < 0")
    original_membership_ids = seeded_staff.ids

    admin = Fabricate(:admin)
    bot = Fabricate(:bot)
    bot.grant_admin!
    bot.bot_role_grants.create!(role: :admin, timeframe: "forever", granted_by: admin)
    credential = Fabricate(:api_key, user: bot, created_by: admin)
    authenticated = Queue.new
    resume = Queue.new
    description = "Pending key for #{bot.username}"
    browser = ActionDispatch::Integration::Session.new(Rails.application)

    allow(ApiKey).to receive(
      :with_authorized_target!,
    ).and_wrap_original do |original, guardian, target_id, &block|
      if guardian.user.id == bot.id
        authenticated << guardian.is_admin?
        raise "Timed out waiting for revocation" unless resume.pop(timeout: 10)
      end
      original.call(guardian, target_id, &block)
    end

    request_thread =
      Thread.new do
        browser.post "/admin/api/keys.json",
                     params: {
                       key: {
                         description:,
                         username: bot.username,
                       },
                     },
                     headers: {
                       "Api-Key" => credential.key,
                     }
      end
    expect(authenticated.pop(timeout: 5)).to eq(true)
    expect(
      User::RevokeBotRole.call(params: { bot_id: bot.id, role: "admin" }, guardian: admin.guardian),
    ).to run_successfully
    resume << true
    expect(request_thread.join(10)).to eq(request_thread)
    expect(browser.response).to have_http_status(:forbidden)
    expect(ApiKey.exists?(created_by_id: bot.id, description:)).to eq(false)
  ensure
    request_thread&.kill&.join if request_thread&.alive?
    ApiKey.where(created_by_id: bot.id).delete_all if bot
    UserHistory.where(target_user_id: bot.id).delete_all if bot
    bot&.destroy!
    admin&.destroy!
    seeded_staff.where.not(id: original_membership_ids).delete_all if original_membership_ids
  end
end
