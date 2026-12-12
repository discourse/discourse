# frozen_string_literal: true

module Jobs
  # Asynchronously send an email
  class InvitePasswordInstructionsEmail < ::Jobs::Base
    def execute(args)
      user =
        if args[:user_id]
          User.find_by(id: args[:user_id])
        else
          raise Discourse::InvalidParameters.new(:username) if args[:username].blank?
          User.find_by_username_or_email(args[:username])
        end
      return if !user && args[:user_id]
      message = InviteMailer.send_password_instructions(user)
      Email::Sender.new(message, :invite_password_instructions).send
    end
  end
end
