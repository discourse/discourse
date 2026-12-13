# frozen_string_literal: true

require "rotp"

RSpec.describe "Grant a bot staff access" do
  fab!(:admin)
  fab!(:bot)

  let(:admin_until) do
    before, after =
      I18n.t("admin_js.admin.bot_roles.until").split("%{date}").map { |part| Regexp.escape(part) }
    /#{before}.+#{after}/
  end
  let(:bot_page) { PageObjects::Pages::AdminBotRoles.new }
  let(:bot_path) { "/admin/users/#{bot.id}/#{bot.username}" }

  it "returns to the bot page after verifying two-factor authentication" do
    factor = Fabricate(:user_second_factor_totp, user: admin)
    sign_in(admin)
    bot_page.visit_bot(bot)

    bot_page.grant("admin")
    expect(page).to have_content(
      I18n.t(
        "second_factor_auth.actions.grant_bot_admin.description",
        username: bot.username,
        timeframe: I18n.t("bot_roles.timeframes.week"),
      ),
    )
    bot_page.verify_totp(ROTP::TOTP.new(factor.data).now)

    expect(page).to have_current_path(bot_path)
    expect(bot_page).to have_managed_admin(admin_until)
    page.refresh
    expect(bot_page).to have_managed_admin(admin_until)
  end

  it "keeps access pending until the admin confirms the email link and returns" do
    sign_in(admin)
    bot_page.visit_bot(bot)

    bot_page.grant("admin")
    expect(page).to have_content(
      I18n.t("admin_js.admin.bot_roles.email_sent", username: bot.username),
    )
    bot_page.dismiss_email_notice
    expect(bot_page).to have_pending_admin

    job = Jobs::BotAdminConfirmationEmail.jobs.last.fetch("args").first
    mail = BotAdminConfirmationMailer.send_email(**job.except("current_site_id").symbolize_keys)
    url =
      URI
        .extract(mail.body.to_s, %w[http https])
        .find { |link| link.include?("/confirm-bot-admin/") }
    visit(URI.parse(url.delete_suffix(")")).path)
    bot_page.confirm_email

    expect(page).to have_current_path(bot_path)
    expect(bot_page).to have_managed_admin(admin_until)
  end
end
