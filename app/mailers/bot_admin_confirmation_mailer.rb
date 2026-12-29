# frozen_string_literal: true

class BotAdminConfirmationMailer < ActionMailer::Base
  include Email::BuildEmailHelper

  def send_email(to_address:, username:, token:, timeframe:, expires_at:)
    build_email(
      to_address,
      template: "bot_admin_confirmation_mailer",
      username: username,
      timeframe: BotRoleGrant.timeframe_label(timeframe, expires_at:),
      timing: I18n.t("bot_roles.confirm.#{expires_at ? "custom_timing" : "default_timing"}"),
      confirm_url:
        confirm_bot_admin_url(
          token:,
          host: Discourse.base_url_no_prefix,
          script_name: Discourse.base_path,
        ),
    )
  end
end
