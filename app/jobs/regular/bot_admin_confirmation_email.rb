# frozen_string_literal: true

module Jobs
  class BotAdminConfirmationEmail < ::Jobs::Base
    sidekiq_options queue: "critical"

    def execute(args)
      message =
        BotAdminConfirmationMailer.send_email(
          **args.slice(:to_address, :username, :token, :timeframe, :expires_at),
        )
      Email::Sender.new(message, :bot_admin_confirmation_message).send
    end
  end
end
