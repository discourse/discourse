# frozen_string_literal: true

class LoginActivator < UserActivator
  include CurrentUser

  def activate
    log_on_user(
      user,
      { authenticated_with_oauth: session[:authenticated_with_oauth] },
      replay_anonymous_action: true,
    )
    user.enqueue_welcome_message("welcome_user")
    success_message
  end

  def success_message
    I18n.t("login.active")
  end
end
