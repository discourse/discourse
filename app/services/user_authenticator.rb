# frozen_string_literal: true

class UserAuthenticator
  def initialize(
    user,
    session,
    authenticator_finder: Users::OmniauthCallbacksController,
    require_password: true
  )
    @user = user
    @session = session
    if session.try(:[], :authentication).is_a?(Hash)
      @auth_result = Auth::Result.from_session_data(session[:authentication], user: user)
    end
    @authenticator_finder = authenticator_finder
    @require_password = require_password
  end

  def start
    if authenticated?
      @user.active = true
<<<<<<< refs/backport/target
      @auth_result.apply_user_attributes!
    end
=======
      @user.verified_associated_account_id = authenticated_associated_account_id
    end
    @auth_result.apply_user_attributes! if @auth_result && (authenticated? || !email_valid?)
>>>>>>> refs/backport/source

    @user.password_required! if !@auth_result && @require_password
    @user.skip_email_validation = true if @auth_result && @auth_result.skip_email_validation
  end

  def has_authenticator?
    !!authenticator
  end

  def finish
    completed = true
    if authenticator
      @user.with_lock do
        if !@user.active || authenticated?
          authenticator.after_create_account(@user, @auth_result)
          confirm_email
        else
          completed = false
        end
      end
    end
    if @session.try(:[], :authentication)
      @session.delete(:authentication)
      @auth_result = nil
      @session[:authenticated_with_oauth] = completed
    end
    completed
  end

  def email_valid?
    @auth_result&.email_valid
  end

<<<<<<< refs/backport/target
=======
  def unstage!(signup_email:)
    if @user.email == signup_email && authenticated? && @auth_result.skip_email_validation
      @user.skip_email_validation = true
    end
    @user.last_seen_at = nil
    @user.unstage!
    @user.email_tokens.where(confirmed: true).destroy_all
  end

>>>>>>> refs/backport/source
  def authenticated?(email: @user.email)
    return false if !@auth_result
    return false if email.blank?
    return false if @auth_result&.email&.downcase != email&.downcase
    return false if !@auth_result.email_valid
    true
  end

  def authenticated_associated_account_id(email: @user.email)
    return if !authenticated?(email: email) || !@auth_result.extra_data.is_a?(Hash)

    identity = @auth_result.extra_data.with_indifferent_access
    return if identity[:provider].blank? || identity[:uid].blank?

    @user
      .user_associated_accounts
      .find_by(provider_name: identity[:provider], provider_uid: identity[:uid])
      &.id
  end

  private

  def confirm_email
    @user.activate if authenticated?
  end

  def authenticator
    if authenticator_name
      @authenticator ||= @authenticator_finder.find_authenticator(authenticator_name)
    end
  end

  def authenticator_name
    @auth_result&.authenticator_name
  end
end
