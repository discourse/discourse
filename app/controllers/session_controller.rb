# frozen_string_literal: true

class SessionController < ApplicationController
  include LoginSecondFactor

  before_action :check_local_login_allowed,
                only: %i[
                  create
                  forgot_password
                  redeem_password_reset_code
                  passkey_challenge
                  passkey_login
                ]
  before_action :ensure_login_code_allowed, only: %i[create_login_code verify_login_code]
  before_action :rate_limit_login, only: %i[create email_login]
  before_action :rate_limit_login_code_request, only: %i[create_login_code]
  before_action :rate_limit_login_code_verify,
                only: %i[verify_login_code redeem_password_reset_code]
  skip_before_action :redirect_to_login_if_required
  skip_before_action :redirect_to_profile_if_required
  skip_before_action :preload_json,
                     :check_xhr,
                     only: %i[sso sso_login sso_provider destroy one_time_password]

  skip_before_action :check_xhr, only: %i[become_admin second_factor_auth_show]

  allow_in_readonly_mode :email_login
  allow_in_staff_writes_only_mode :create,
                                  :forgot_password,
                                  :redeem_password_reset_code,
                                  :create_login_code,
                                  :verify_login_code,
                                  :sso_login_second_factor,
                                  :second_factor_auth_perform

  # Every SessionController action is part of auth. An archived site permits
  # all of them so existing users can log in, log out, and reset passwords.
  # New account creation via these actions (SSO first-login, invite login code)
  # is blocked at the model layer by guards in DiscourseConnect and
  # InviteRedeemer.
  skip_before_action :block_if_archived

  ACTIVATE_USER_KEY = "activate_user"
  FORGOT_PASSWORD_EMAIL_LIMIT_PER_DAY = 6
  LOGIN_CODE_SIGNUP_KEY_PREFIX = "login-code-signup-"
  LOGIN_CODE_USERNAME_STEP_KEY = "login-code-username-step"
  # Only InvitesController#sso may write this key. Nothing else in the session
  # is proof that the user chose to redeem an invite.
  DISCOURSE_CONNECT_INVITE_KEY = "discourse-connect-invite-key"
  GENERATED_USERNAME_SIGNUP_KEY_PREFIX = "login-code-generated-username-"
  GENERATED_USERNAME_SIGNUP_INDEX_KEY = "login-code-generated-username-ids"
  GENERATED_USERNAME_ATTEMPTS = 5
  SSO_PROVIDER_2FA_CONFIRMED_KEY = "sso_provider_2fa_confirmed"

  def csrf
    render json: { csrf: form_authenticity_token }
  end

  def sso
    raise Discourse::NotFound unless SiteSetting.enable_discourse_connect?

    destination_url = cookies[:destination_url] || server_session[:destination_url]
    return_path = params[:return_path] || path("/")

    if destination_url && return_path == path("/")
      uri = URI.parse(destination_url)
      return_path = "#{uri.path}#{uri.query ? "?#{uri.query}" : ""}"
    end

    server_session.delete(:destination_url)
    cookies.delete(:destination_url)

    sso = DiscourseConnect.generate_sso(return_path, server_session:)
    connect_verbose_warn { "Verbose SSO log: Started SSO process\n\n#{sso.diagnostics}" }
    redirect_to sso_url(sso), allow_other_host: true
  end

  def sso_provider(payload = nil, confirmed_2fa_during_login = false)
    raise Discourse::NotFound unless SiteSetting.enable_discourse_connect_provider

    if is_api? || is_user_api? || request.env["HTTP_X_SHARED_SESSION_KEY"]
      raise Discourse::InvalidAccess
    end

    if current_user && !confirmed_2fa_during_login && params[:second_factor_nonce].blank?
      token_id = request.env[Auth::DefaultCurrentUserProvider::USER_TOKEN_KEY]&.id
      if token_id
        stored = server_session[SSO_PROVIDER_2FA_CONFIRMED_KEY]
        expected = { user_id: current_user.id, token_id:, payload: payload || request.query_string }
        if stored == expected &&
             server_session.compare_and_set(
               SSO_PROVIDER_2FA_CONFIRMED_KEY,
               expected: stored,
               replacement: nil,
             )
          confirmed_2fa_during_login = true
        end
      end
    end

    result =
      run_second_factor!(
        SecondFactor::Actions::DiscourseConnectProvider,
        # A provider request resumed by login starts its own action.
        nonce: payload ? nil : params[:second_factor_nonce].presence,
        action_data: {
          payload: payload,
          confirmed_2fa_during_login: confirmed_2fa_during_login,
        },
      )

    if result.second_factor_auth_skipped?
      data = result.data
      if data[:logout]
        PushNotificationPusher.clear_subscriptions(current_user) if current_user
        destroy(trusted_return_url: data[:return_sso_url])
        return
      end

      if data[:no_current_user]
        if data[:prompt] == "none"
          redirect_to data[:sso_redirect_url], allow_other_host: true
          return
        else
          cookies[:sso_payload] = payload || request.query_string
          redirect_to path("/login")
          return
        end
      end

      if request.xhr?
        # This is needed for DiscourseConnect provider to redirect users correctly
        cookies[:sso_destination_url] = data[:sso_redirect_url]
        render json: success_json.merge(redirect_url: data[:sso_redirect_url])
      else
        redirect_to data[:sso_redirect_url], allow_other_host: true
      end
    elsif result.no_second_factors_enabled?
      if request.xhr?
        # This is needed for DiscourseConnect provider to redirect users correctly
        cookies[:sso_destination_url] = result.data[:sso_redirect_url]
      else
        redirect_to result.data[:sso_redirect_url], allow_other_host: true
      end
    elsif result.second_factor_auth_completed?
      redirect_url = result.data[:sso_redirect_url]
      render json: success_json.merge(redirect_url: redirect_url)
    end
  rescue DiscourseConnectProvider::BlankSecret
    render plain: I18n.t("discourse_connect.missing_secret"), status: :bad_request
  rescue DiscourseConnectProvider::ParseError
    # Do NOT pass the error text to the client, it would give them the correct signature
    render plain: I18n.t("discourse_connect.login_error"), status: :unprocessable_entity
  rescue DiscourseConnectProvider::BlankReturnUrl
    render plain: "return_sso_url is blank, it must be provided", status: :bad_request
  rescue DiscourseConnectProvider::InvalidParameterValueError => e
    render plain: I18n.t("discourse_connect.invalid_parameter_value", param: e.param),
           status: :bad_request
  end

  # For use in development mode only when login options could be limited or disabled.
  # NEVER allow this to work in production.
  if !Rails.env.production?
    skip_before_action :check_xhr, only: [:become]

    def become
      raise Discourse::InvalidAccess if Rails.env.production?

      if ENV["DISCOURSE_DEV_ALLOW_ANON_TO_IMPERSONATE"] != "1"
        return render_dev_impersonation_disabled
      end

      user = User.find_by_username(params[:session_id])

      if user.blank?
        return render plain: "User #{params[:session_id]} not found", status: :forbidden
      elsif !user.active?
        return render plain: "User #{params[:session_id]} is not active", status: :forbidden
      end

      log_on_user(user)

      if params[:redirect] == "false"
        render plain: "Signed in to #{params[:session_id]} successfully"
      else
        redirect_to path("/")
      end
    end
  end

  def become_admin
    if ENV["DISCOURSE_DEV_ALLOW_ANON_TO_IMPERSONATE"] != "1"
      return render_dev_impersonation_disabled
    end

    admin = User.real.admins.first
    raise Discourse::NotFound if !admin

    redirect_to session_become_path(admin.username)
  end

  if Rails.env.test?
    skip_before_action :check_xhr, only: :test_second_factor_restricted_route

    def test_second_factor_restricted_route
      target_user = User.find_by_username(params[:username]) || current_user
      raise "user required" if !target_user
      result =
        run_second_factor!(TestSecondFactorAction, target_user: target_user) do |manager|
          manager.allow_backup_codes! if params[:allow_backup_codes]
        end
      if result.no_second_factors_enabled?
        render json: { result: "no_second_factors_enabled" }
      else
        render json: { result: "second_factor_auth_completed" }
      end
    rescue StandardError => e
      # Normally this would be checked by the consumer before calling `run_second_factor!`
      # but since this is a test route, we allow passing a bad value into the API, catch the error
      # and return a JSON response to assert against.
      if e.message == "running 2fa against another user is not allowed"
        render json: { result: "wrong user" }, status: :bad_request
      else
        raise e
      end
    end
  end

  def sso_login
    raise Discourse::NotFound unless SiteSetting.enable_discourse_connect
    raise Discourse::ReadOnly if @readonly_mode && !@staff_writes_only_mode

    params.require(:sso)
    params.require(:sig)

    begin
      sso = DiscourseConnect.parse(request.query_string, server_session:)
    rescue DiscourseConnect::PayloadParseError => e
      connect_verbose_warn do
        "Verbose SSO log: Payload is not base64\n\n#{e.message}\n\n#{sso&.diagnostics}"
      end

      return render_sso_error(text: I18n.t("discourse_connect.payload_parse_error"), status: 422)
    rescue DiscourseConnect::BlankSecretError
      connect_verbose_warn { "Verbose SSO log: blank secret detected" }

      return render_sso_error(text: I18n.t("discourse_connect.signature_error"), status: 422)
    rescue DiscourseConnect::SignatureError => e
      connect_verbose_warn do
        "Verbose SSO log: Signature verification failed\n\n#{e.message}\n\n#{sso&.diagnostics}"
      end

      # Do NOT pass the error text to the client, it would give them the correct signature
      return render_sso_error(text: I18n.t("discourse_connect.signature_error"), status: 422)
    end

    if !sso.nonce_valid?
      connect_verbose_warn { "Verbose SSO log: #{sso.nonce_error}\n\n#{sso.diagnostics}" }
      return render_sso_error(text: I18n.t("discourse_connect.timeout_expired"), status: 419)
    end

    if ScreenedIpAddress.should_block?(request.remote_ip)
      connect_verbose_warn do
        "Verbose SSO log: IP address is blocked #{request.remote_ip}\n\n#{sso.diagnostics}"
      end
      return render_sso_error(text: I18n.t("discourse_connect.unknown_error"), status: 500)
    end

    return_path = sso.return_path
    sso.expire_nonce!

    begin
      invite = validate_invitation!(sso)

      if user = sso.lookup_or_create_user(request.remote_ip)
        raise Discourse::ReadOnly if @staff_writes_only_mode && !user.staff?

        if payload = login_error_check(user)
          render_sso_error(text: payload[:error], status: 403)
          return
        end

        # we only want to redeem the invite if
        # the user has not already redeemed an invite
        # (covers the same SSO user visiting an invite link) and email
        # activation is no longer pending (either the account is already
        # active or the provider is not requiring activation), otherwise
        # an unverified email could redeem the invite and be signed in
        can_redeem_invite =
          invite.present? && user.invited_user.blank? && (user.active? || !sso.require_activation)

        if SiteSetting.must_approve_users? && !user.approved?
          redeem_invitation(invite, user, **sso_invite_attributes(sso)) if can_redeem_invite

          if SiteSetting.discourse_connect_not_approved_url.present?
            redirect_to SiteSetting.discourse_connect_not_approved_url, allow_other_host: true
          else
            render_sso_error(text: I18n.t("discourse_connect.account_not_approved"), status: 403)
          end

          return
        elsif !user.active? && !can_redeem_invite
          activation = UserActivator.new(user, request, server_session, cookies)
          activation.finish
          server_session["user_created_message"] = activation.message
          return redirect_to(users_account_created_path)
        end

        # A same-account callback without an invite keeps the existing session and grants no new proof.
        if user.id != current_user&.id || can_redeem_invite
          start_login_second_factor!(
            flow: "discourse_connect",
            target_user: user,
            callback_path: session_sso_login_second_factor_path,
          ) do
            {
              identity_id: user.single_sign_on_record.id,
              external_id: sso.external_id.to_s,
              email: user.email,
              return_path:,
              initially_active: user.active?,
              invite_id: can_redeem_invite ? invite.id : nil,
              invite_attributes: can_redeem_invite ? sso_invite_attributes(sso) : nil,
            }
          end
        end

        if can_redeem_invite
          invite_path = redeem_sso_invitation(invite, user, **sso_invite_attributes(sso))
          return_path = invite_path if invite_path
        end
        return render_sso_error(text: I18n.t("login.not_activated"), status: 403) if !user.active?

        login_sso_user(user, sso:)
        redirect_to sso_login_return_path(return_path), allow_other_host: true
      else
        render_sso_error(text: I18n.t("discourse_connect.not_found"), status: 500)
      end
    rescue ActiveRecord::RecordInvalid => e
      connect_verbose_warn { <<~TEXT }
        Verbose SSO log: Record was invalid: #{e.record.class.name} #{e.record.id}
        #{e.record.errors.to_h}

        Attributes:
        #{e.record.attributes.slice(*DiscourseConnectBase::ACCESSORS.map(&:to_s))}

        SSO Diagnostics:
        #{sso.diagnostics}
      TEXT

      text = nil

      # If there's a problem with the email we can explain that
      if e.record.is_a?(User) && e.record.errors[:primary_email].present?
        if e.record.email.blank?
          text = I18n.t("discourse_connect.no_email")
        else
          text =
            I18n.t("discourse_connect.email_error", email: ERB::Util.html_escape(e.record.email))
        end
      end

      render_sso_error(text: text || I18n.t("discourse_connect.unknown_error"), status: 500)
    rescue DiscourseConnect::BlankExternalId
      render_sso_error(text: I18n.t("discourse_connect.blank_id_error"), status: 500)
    rescue Invite::ValidationFailed => e
      render_sso_error(text: e.message, status: 400)
    rescue Invite::RedemptionFailed => e
      render_sso_error(text: I18n.t("discourse_connect.invite_redeem_failed"), status: 412)
    rescue Invite::UserExists => e
      render_sso_error(text: e.message, status: 412)
    rescue SecondFactor::AuthManager::SecondFactorRequired, Discourse::ReadOnly
      # The application handles these responses; they are not SSO protocol errors.
      raise
    rescue => e
      message = +"Failed to create or lookup user: #{e}."
      message << "  "
      message << "  #{sso.diagnostics}"
      message << "  "
      message << "  #{e.backtrace.join("\n")}"

      Rails.logger.error(message)

      render_sso_error(text: I18n.t("discourse_connect.unknown_error"), status: 500)
    end
  end

  def sso_login_second_factor
    raise Discourse::NotFound unless SiteSetting.enable_discourse_connect
    raise Discourse::InvalidAccess if ScreenedIpAddress.should_block?(request.remote_ip)

    user, payload, = complete_login_second_factor!(flow: "discourse_connect")
    raise Discourse::ReadOnly if @staff_writes_only_mode && !user.staff?

    if user.email != payload[:email] ||
         !SingleSignOnRecord.exists?(
           id: payload[:identity_id],
           user_id: user.id,
           external_id: payload[:external_id],
         )
      raise Discourse::InvalidAccess
    end

    if error = login_error_check(user)&.dig(:error)
      return render_json_error(error, status: :forbidden)
    end
    if SiteSetting.must_approve_users? && !user.approved?
      return render_json_error(I18n.t("discourse_connect.account_not_approved"), status: :forbidden)
    end
    if user.staged? || (!user.active? && payload[:initially_active] != false)
      return render_json_error(I18n.t("login.not_activated"), status: :forbidden)
    end

    return_path = payload[:return_path]
    if payload[:invite_id] && user.invited_user.blank?
      invite = Invite.find_by(id: payload[:invite_id])
      attributes = payload[:invite_attributes].symbolize_keys
      if invite&.redeemable? && (!invite.is_email_invite? || invite.email == attributes[:email])
        invite_path = redeem_sso_invitation(invite, user, **attributes)
        return_path = invite_path if invite_path
      end
    end
    return render_json_error(I18n.t("login.not_activated"), status: :forbidden) if !user.active?

    login_sso_user(user)
    render json: { redirect_url: sso_login_return_path(return_path), reload: true }
  rescue Invite::RedemptionFailed
    render_json_error(
      I18n.t("discourse_connect.invite_redeem_failed"),
      status: :precondition_failed,
    )
  rescue Invite::UserExists => e
    render_json_error(e.message, status: :precondition_failed)
  end

  def create
    params.require(:login)
    password = params.require(:password)

    if !password.is_a?(String) || password.length > User.max_password_length
      return invalid_credentials
    end

    user = User.find_by_username_or_email(normalized_login_param)

    raise Discourse::ReadOnly if @staff_writes_only_mode && !user&.staff?

    rate_limit_second_factor_by_ip!

    if user.present?
      # If their password is incorrect
      if !user.confirm_password?(password)
        invalid_credentials
        return
      end

      # If the site requires user approval and the user is not approved yet
      if login_not_approved_for?(user)
        render json: login_not_approved
        return
      end

      # User signed on with username and password, so let's prevent the invite link
      # from being used to log in (if one exists).
      Invite.invalidate_for_email(user.email)

      # User's password has expired so they need to reset it
      if user.password_expired?(password)
        render json: { error: "expired", reason: "expired" }
        return
      end
    else
      invalid_credentials
      return
    end

    if payload = login_error_check(user)
      return render json: payload
    end

    rate_limit_second_factor_by_account!(user)

    second_factor_auth_result = authenticate_second_factor(user)
    return render(json: @second_factor_failure_payload) if !second_factor_auth_result.ok

    if user.active && user.email_confirmed?
      login(user, second_factor_auth_result: second_factor_auth_result)
    else
      not_activated(user)
    end
  end

  def passkey_challenge
    render json: DiscourseWebauthn.stage_challenge(current_user, server_session)
  end

  def passkey_login
    raise Discourse::NotFound unless SiteSetting.enable_passkeys

    params.require(:publicKeyCredential)

    security_key =
      ::DiscourseWebauthn::AuthenticationService.new(
        nil,
        params[:publicKeyCredential],
        session: server_session,
        factor_type: UserSecurityKey.factor_types[:first_factor],
      ).authenticate_security_key

    user = User.where(id: security_key.user_id, active: true).first

    if login_not_approved_for?(user)
      render json: login_not_approved
      return
    end

    if payload = login_error_check(user)
      return render json: payload
    end

    if user.email_confirmed?
      login(user, passkey_login: true)
    else
      not_activated(user)
    end
  rescue ::DiscourseWebauthn::SecurityKeyError => err
    render_json_error(err.message, status: 401)
  end

  def email_login_info
    token = params[:token]
    matched_token = EmailToken.confirmable(token, scope: EmailToken.scopes[:email_login])
    user = matched_token&.user

    check_local_login_allowed(user: user, check_login_via_email: true)

    if matched_token
      response = { can_login: true, token: token, token_email: matched_token.email }

      matched_user = matched_token.user
      if matched_user&.totp_or_backup_codes_enabled?
        response.merge!(
          second_factor_required: true,
          backup_codes_enabled: matched_user&.backup_codes_enabled?,
          totp_enabled: matched_user&.totp_enabled?,
        )
      end

      if matched_user&.security_keys_enabled?
        DiscourseWebauthn.stage_challenge(matched_user, server_session)
        response.merge!(
          DiscourseWebauthn.allowed_credentials(matched_user, server_session).merge(
            security_key_required: true,
          ),
        )
      end

      render json: response
    else
      render json: {
               can_login: false,
               error: I18n.t("email_login.invalid_token", base_url: Discourse.base_url),
             }
    end
  end

  def email_login
    token = params[:token]
    user = EmailToken.confirmable(token, scope: EmailToken.scopes[:email_login])&.user

    check_local_login_allowed(user: user, check_login_via_email: true)
    rate_limit_second_factor!(user)

    if user.present? && !authenticate_second_factor(user).ok
      return render(json: @second_factor_failure_payload)
    end

    if user = EmailToken.confirm(token, scope: EmailToken.scopes[:email_login])
      if @staff_writes_only_mode
        raise Discourse::ReadOnly unless user.staff?
      elsif @readonly_mode
        raise Discourse::ReadOnly unless user.admin?
      end

      if login_not_approved_for?(user)
        return render json: login_not_approved
      elsif payload = login_error_check(user)
        return render json: payload
      else
        user.update_timezone_if_missing(params[:timezone])
        log_on_user(user, replay_anonymous_action: true)
        Auth::SessionConfirmation.mark_fresh_login!(request, user)
        return render json: success_json
      end
    end

    render json: { error: I18n.t("email_login.invalid_token", base_url: Discourse.base_url) }
  end

  def create_login_code
    expires_now

    # Render the same response as a successful request so bots can't probe
    # the endpoint. Sending no email at all for honeypot failures matches
    # the behavior for emails we refuse to deliver to.
    return render json: success_json if login_code_honeypot_fails?

    return request_invite_login_code if params[:invite_key].present?

    EmailLoginCode::Request.call(
      service_params.deep_merge(ip_address: request.remote_ip),
    ) do |result|
      on_success { render json: success_json }
      on_failed_policy(:can_register_from_ip) do
        render json: login_code_registration_ip_limit_error
      end
      on_failed_policy(:email_domain_allowed) do
        render json: {
                 error: User.new.errors.full_message(:email, I18n.t("user.email.not_allowed")),
               }
      end
      on_failed_contract do |contract|
        render json: failed_json.merge(errors: contract.errors.full_messages), status: :bad_request
      end
    end
  end

  def verify_login_code
    expires_now

    return complete_verified_login_code_signup if params[:signup_token].present?

    EmailLoginCode::Verify.call(login_code_verification_params) do |result|
      on_success { |user:| process_verified_login_code(user) }
      on_failed_contract do |contract|
        render json: failed_json.merge(errors: contract.errors.full_messages), status: :bad_request
      end
      on_failure { render json: invalid_login_code }
    end
  end

  def one_time_password
    user = one_time_password_user
    @otp_user = user

    if user
      if current_user&.id == user.id
        Discourse.redis.del "otp_#{params[:token]}"
        return redirect_to path("/")
      elsif request.post?
        if payload = login_error_check(user)
          @error = payload[:error]
        else
          # Re-check the token under the credential lock so a password change
          # cannot commit between the check and the new session being created.
          logged_in =
            user.with_credential_lock do
              next false if one_time_password_user != user

              log_on_user(user, replay_anonymous_action: true)
              Discourse.redis.del "otp_#{params[:token]}"
              true
            end
          return redirect_to path("/") if logged_in

          @error = I18n.t("user_api_key.invalid_token")
        end
      else
        # Display the form
      end
    else
      @error = I18n.t("user_api_key.invalid_token")
    end

    render layout: "no_ember", locals: { hide_auth_buttons: true }
  end

  def second_factor_auth_show
    nonce = params.require(:nonce)
    challenge = nil
    error_key = nil
    user = nil
    status_code = 200
    begin
      challenge =
        SecondFactor::AuthManager.find_second_factor_challenge(
          nonce: nonce,
          server_session:,
          request:,
          current_user:,
        )
    rescue SecondFactor::BadChallenge => exception
      error_key = exception.error_translation_key
      status_code = exception.status_code
    end

    json = {}
    if challenge
      user = User.find(challenge[:target_user_id])
      json.merge!(
        totp_enabled: user.totp_enabled?,
        backup_enabled: user.backup_codes_enabled?,
        allowed_methods: challenge[:allowed_methods],
      )
      passkeys_for_2fa =
        challenge[:allowed_methods].include?(UserSecondFactor.methods[:passkey]) &&
          user.passkeys_available_as_second_factor?
      if user.security_keys_enabled? || passkeys_for_2fa
        DiscourseWebauthn.stage_challenge(user, server_session)
        json.merge!(
          DiscourseWebauthn.allowed_credentials(
            user,
            server_session,
            include_passkeys: passkeys_for_2fa,
          ),
        )
        json[:security_keys_enabled] = user.security_keys_enabled?
        json[:passkeys_enabled] = passkeys_for_2fa
      else
        json[:security_keys_enabled] = false
        json[:passkeys_enabled] = false
      end
      json[:description] = challenge[:description] if challenge[:description]
    else
      json[:error] = I18n.t(error_key)
    end

    respond_to do |format|
      format.html do
        store_preloaded("2fa_challenge_data", MultiJson.dump(json))
        raise ApplicationController::RenderEmpty.new
      end

      format.json { render json: json, status: status_code }
    end
  end

  def second_factor_auth_perform
    nonce = params.require(:nonce)
    challenge =
      SecondFactor::AuthManager.find_second_factor_challenge(
        nonce:,
        server_session:,
        request:,
        current_user:,
      )
    user = User.find(challenge.fetch(:target_user_id))
    if @staff_writes_only_mode && !current_user&.staff?
      unless user.staff? && challenge[:action] == SecondFactor::Actions::Login.name
        raise Discourse::ReadOnly
      end
    end

    second_factor_method = params[:second_factor_method].to_i
    raise Discourse::InvalidAccess if challenge[:allowed_methods].exclude?(second_factor_method)
    unless user.valid_second_factor_method_for_user?(second_factor_method)
      raise Discourse::InvalidAccess
    end

    if !challenge[:successful]
      rate_limit_second_factor!(user)
      second_factor_auth_result = user.authenticate_second_factor(params, server_session)
      unless second_factor_auth_result.ok
        error = second_factor_auth_result.to_h.slice(:ok, :error, :reason)
        return render json: failed_json.merge(error), status: :bad_request
      end
      # A no-factor login also returns OK. It isn't proof for a pending challenge.
      unless second_factor_auth_result.used_2fa_method == second_factor_method
        raise Discourse::InvalidAccess
      end
      SecondFactor::AuthManager.mark_challenge_successful!(
        challenge,
        server_session:,
        used_2fa_method: second_factor_auth_result.used_2fa_method,
      )
    end
    render json: {
             ok: true,
             callback_method: challenge[:callback_method],
             callback_path: challenge[:callback_path],
             redirect_url: challenge[:redirect_url],
           },
           status: :ok
  rescue SecondFactor::BadChallenge => error
    render json:
             failed_json.merge(
               ok: false,
               error: I18n.t(error.error_translation_key),
               reason: "challenge_not_found_or_expired",
             ),
           status: error.status_code
  end

  def forgot_password
    params.require(:login)

    if ScreenedIpAddress.should_block?(request.remote_ip)
      return render_json_error(I18n.t("login.reset_not_allowed_from_ip_address"))
    end

    RateLimiter.new(nil, "forgot-password-hr-#{request.remote_ip}", 6, 1.hour).performed!
    RateLimiter.new(nil, "forgot-password-min-#{request.remote_ip}", 3, 1.minute).performed!
    RateLimiter.new(
      nil,
      "forgot-password-param-day-#{normalized_login_param}",
      FORGOT_PASSWORD_EMAIL_LIMIT_PER_DAY,
      1.day,
    ).performed!

    user =
      if SiteSetting.hide_email_address_taken && !current_user&.staff?
        if !EmailAddressValidator.valid_value?(normalized_login_param)
          raise Discourse::InvalidParameters.new(:login)
        end
        User.real.where(staged: false).find_by_email(Email.downcase(normalized_login_param))
      else
        User.real.where(staged: false).find_by_username_or_email(normalized_login_param)
      end

    if user
      raise Discourse::ReadOnly if @staff_writes_only_mode && !user.staff?
      enqueue_password_reset_for_user(user)
    else
      server_session.delete(:password_reset_code)
    end

    json = success_json
    json[:email_code] = true if password_reset_via_code?(user)
    json[:user_found] = user.present? if !SiteSetting.hide_email_address_taken
    render json: json
  rescue RateLimiter::LimitExceeded
    render_json_error(I18n.t("rate_limiter.slow_down"))
  end

  def redeem_password_reset_code
    expires_now
    if !UpcomingChanges.enabled_for_user?(:enable_local_logins_via_code, current_user)
      raise Discourse::NotFound
    end

    reset_code = server_session[:password_reset_code] || {}
    User::CreatePasswordResetToken.call(
      service_params.deep_merge(
        login_code_id: reset_code[:login_code_id],
        user_id: reset_code[:user_id],
      ),
    ) do
      on_success do |email_token:|
        server_session.delete(:password_reset_code)
        render json:
                 success_json.merge(redirect_url: path("/u/password-reset/#{email_token.token}"))
      end
      on_failed_policy(:can_write) { raise Discourse::ReadOnly }
      on_failure { render json: invalid_login_code }
    end
  end

  def current
    if current_user.present?
      render_serialized(current_user, CurrentUserSerializer, { login_method: login_method })
    else
      render body: nil, status: :not_found
    end
  end

  def destroy(trusted_return_url: nil)
    return_url = params[:return_url].presence
    if return_url
      begin
        uri = URI(return_url)
        return_url = nil if uri.host.present? || uri.scheme.present? || !uri.path&.start_with?("/")
      rescue URI::Error, ArgumentError
        return_url = nil
      end
    end

    redirect_url = trusted_return_url || return_url || SiteSetting.logout_redirect.presence

    redirect_url ||=
      if SiteSetting.login_required
        uses_sso = SiteSetting.enable_discourse_connect
        has_one_auth = !SiteSetting.enable_local_logins && Discourse.enabled_authenticators.one?
        path("/login-required") if uses_sso || has_one_auth
      end

    redirect_url ||= path("/")

    data = {
      redirect_url: redirect_url,
      user: current_user,
      client_ip: request&.ip,
      user_agent: request&.user_agent,
    }

    DiscourseEvent.trigger(:before_session_destroy, data)

    # `redirect_url` might have been updated by a `before_session_destroy` listener
    redirect_url = data[:redirect_url]

    push_subscription =
      begin
        if params[:push_subscription].is_a?(ActionController::Parameters)
          params.require(:push_subscription).permit(:endpoint, keys: %i[p256dh auth])
        end
      rescue StandardError
        nil # best-effort: malformed push_subscription should never block logout
      end

    reset_session
    log_off_user(push_subscription:)

    if request.xhr?
      render json: { redirect_url: }
    else
      redirect_to redirect_url, allow_other_host: true
    end
  end

  def get_honeypot_value
    server_session[HONEYPOT_KEY] = honeypot_value
    server_session[CHALLENGE_KEY] = challenge_value

    render json: {
             value: honeypot_value,
             challenge: challenge_value,
             expires_in: ServerSession.expiry,
           }
  end

  def scopes
    if is_api?
      key = request.env[Auth::DefaultCurrentUserProvider::HEADER_API_KEY]
      api_key = ApiKey.active.with_key(key).first
      render_serialized(api_key.api_key_scopes, ApiKeyScopeSerializer, root: "scopes")
    else
      render body: nil, status: :not_found
    end
  end

  protected

  def normalized_login_param
    login = params[:login].to_s
    if login.present?
      login = login[1..-1] if login[0] == "@"
      User.normalize_username(login.strip)[0..100]
    else
      nil
    end
  end

  def check_local_login_allowed(user: nil, check_login_via_email: false)
    # admin-login can get around enabled SSO/disabled local logins
    return if user&.admin?

    if (check_login_via_email && !SiteSetting.enable_local_logins_via_email) ||
         SiteSetting.enable_discourse_connect || !SiteSetting.enable_local_logins
      raise Discourse::InvalidAccess, "SSO takes over local login or the local login is disallowed."
    end
  end

  private

  def render_dev_impersonation_disabled
    render plain: <<~TEXT, status: :forbidden
      To enable impersonating any user without typing passwords set the following ENV var

      export DISCOURSE_DEV_ALLOW_ANON_TO_IMPERSONATE=1

      You can do that in your bashrc of bash profile file or the script you use to launch the web server
    TEXT
  end

  def one_time_password_user
    payload = JSON.parse(Discourse.redis.get("otp_#{params[:token]}").to_s)
    return if !payload.is_a?(Hash)

    user = User.find_by(id: payload["user_id"])
    user if user&.one_time_password_payload_valid?(payload)
  rescue JSON::ParserError
    nil
  end

  def connect_verbose_warn(&blk)
    Rails.logger.warn(blk.call) if SiteSetting.verbose_discourse_connect_logging
  end

  def authenticate_second_factor(user)
    second_factor_authentication_result = user.authenticate_second_factor(params, server_session)
    if !second_factor_authentication_result.ok
      failure_payload = second_factor_authentication_result.to_h
      if user.security_keys_enabled?
        DiscourseWebauthn.stage_challenge(user, server_session)
        failure_payload.merge!(DiscourseWebauthn.allowed_credentials(user, server_session))
      end
      @second_factor_failure_payload = failed_json.merge(failure_payload)
      return second_factor_authentication_result
    end

    second_factor_authentication_result
  end

  def login_error_check(user)
    return failed_to_login(user) if user.suspended?

    return not_allowed_from_ip_address(user) if ScreenedIpAddress.should_block?(request.remote_ip)

    if ScreenedIpAddress.block_admin_login?(user, request.remote_ip)
      admin_not_allowed_from_ip_address(user)
    end
  end

  def login_not_approved_for?(user)
    SiteSetting.must_approve_users? && !user.approved? && !user.admin?
  end

  def ensure_login_code_allowed
    if !UpcomingChanges.enabled_for_user?(:enable_local_logins_via_code, current_user)
      raise Discourse::NotFound
    end
    # Code login is a delivery variant of email login, so it also requires
    # `enable_local_logins_via_email` (checked via `check_login_via_email`).
    check_local_login_allowed(check_login_via_email: true)
    redirect_to path("/") if current_user
  end

  def rate_limit_login_code_request
    RateLimiter.new(nil, "login-code-hour-#{request.remote_ip}", 30, 1.hour).performed!
    RateLimiter.new(nil, "login-code-min-#{request.remote_ip}", 6, 1.minute).performed!

    invite = login_code_invite
    email = (invite&.email.presence || params[:email]).to_s.strip.downcase
    if email.present?
      RateLimiter.new(
        nil,
        "login-code-email-#{Digest::SHA256.hexdigest(email)}",
        3,
        1.hour,
      ).performed!
    end
  end

  def rate_limit_login_code_verify
    RateLimiter.new(nil, "login-code-verify-hour-#{request.remote_ip}", 30, 1.hour).performed!
    RateLimiter.new(nil, "login-code-verify-min-#{request.remote_ip}", 6, 1.minute).performed!
  end

  def login_code_honeypot_fails?
    return false if is_api?
    params[:password_confirmation] != honeypot_value ||
      params[:challenge] != challenge_value.try(:reverse)
  end

  def process_verified_login_code(matched_user)
    # Existing-user login is allowed while archived; account creation is not.
    # The model-layer guard in CreateFromVerifiedEmail exists too, but the
    # Service framework swallows exceptions inside ModelStep, so raising here
    # is what actually surfaces the 503 archive response.
    raise Discourse::SiteArchived if SiteSetting.site_archived && matched_user.nil?

    if matched_user&.requires_second_factor_for_login?
      if missing_second_factor_params?
        return render json: login_code_second_factor_info(matched_user)
      end

      rate_limit_second_factor!(matched_user)
      if !authenticate_second_factor(matched_user).ok
        return render json: @second_factor_failure_payload
      end
    end

    return process_verified_invite_login_code(matched_user) if params[:invite_key].present?

    return begin_verified_login_code_signup if pending_approval_signup?(matched_user)

    if matched_user.nil? && registration_via_login_code_open?
      user_fields_required = signup_user_fields_missing?
      name_required = signup_full_name_missing?
      if user_fields_required || name_required
        return render json: { user_fields_required:, name_required: }
      end
    end

    login_code = EmailLoginCode.login.active.for_email(params[:email].to_s.strip).first
    generated_username =
      generated_username_signup?(
        login_code,
        params[:email],
        params[:username],
        params[:signup_context],
      )
    EmailLoginCode::Redeem.call(
      service_params.deep_merge(
        ip_address: request.remote_ip,
        options: {
          generated_username:,
          generated_username_login_code_id: login_code&.id,
        },
      ),
    ) do |result|
      on_success do |user:, existing_user:|
        login_with_login_code(user, created_account: existing_user.nil?)
      end
      on_failed_policy(:can_register_new_account) do
        render json: { error: I18n.t("login.new_registrations_disabled") }
      end
      on_failed_policy(:can_register_from_ip) do
        render json: login_code_registration_ip_limit_error
      end
      on_failed_policy(:username_allowed) do
        if generated_username
          render_signup_username_required(
            result[:params].email,
            login_code: result[:login_code],
            signup_context: params[:signup_context],
          )
        else
          render json: { username_errors: [I18n.t("login.reserved_username")] }
        end
      end
      on_failed_policy(:required_fields_provided) do
        render json: { error: I18n.t("login.missing_user_field") }
      end
      on_failed_policy(:required_full_name_provided) do
        render json: { error: I18n.t("login.missing_full_name") }
      end
      on_failed_policy(:required_username_provided) do
        render_signup_username_required(
          result[:params].email,
          login_code: result[:login_code],
          signup_context: params[:signup_context],
        )
      end
      on_model_errors(:user) do |user|
        if generated_username && user.errors[:username].present?
          render_signup_username_required(
            result[:params].email,
            login_code: result[:login_code],
            signup_context: params[:signup_context],
          )
        else
          render json: login_code_account_error(user)
        end
      end
      on_failed_contract do |contract|
        render json: failed_json.merge(errors: contract.errors.full_messages), status: :bad_request
      end
      on_failure { render json: invalid_login_code }
    end
  end

  # Required signup details are only collected once the code has proven
  # ownership of the inbox, so these responses can't be used to probe whether
  # an account exists.
  def pending_approval_signup?(matched_user)
    matched_user.nil? && registration_via_login_code_open? && SiteSetting.must_approve_users? &&
      !EmailValidator.can_auto_approve_user?(params[:email].to_s.strip.downcase)
  end

  def begin_verified_login_code_signup
    login_code = EmailLoginCode.login.active.for_email(params[:email].to_s.strip).first
    return render json: invalid_login_code if login_code.blank?

    token = SecureRandom.hex(32)
    expires_in = (login_code.expires_at - Time.zone.now).ceil
    return render json: invalid_login_code if expires_in <= 0

    proof = { email: login_code.email, code: params[:code] }.merge(verified_login_code_signup_proof)
    server_session.set("#{LOGIN_CODE_SIGNUP_KEY_PREFIX}#{token}", proof, expires: expires_in)

    username =
      UserNameSuggester.suggest(login_code.email, allow_generic_fallback: false) ||
        RandomUsernameGenerator.generate

    render json: {
             signup_details_required: true,
             signup_token: token,
             username: username,
             expires_in: expires_in,
           }
  end

  def complete_verified_login_code_signup
    token = params[:signup_token].to_s
    proof = verified_login_code_signup_proof_for(token)
    return render json: invalid_login_code if !proof.is_a?(Hash)

    key = "#{LOGIN_CODE_SIGNUP_KEY_PREFIX}#{token}"
    return render json: invalid_login_code if !SiteSetting.must_approve_users?
    return render json: invalid_login_code if EmailValidator.can_auto_approve_user?(proof[:email])

    signup_params = params.permit(:username, :name, :password, user_fields: {}).to_h
    EmailLoginCode::Redeem.call(
      service_params.deep_merge(
        ip_address: request.remote_ip,
        params:
          signup_params.merge(
            email: proof[:email],
            code: proof[:code],
            new_account_required: true,
            username_required: true,
          ),
      ),
    ) do |result|
      on_success do |user:, existing_user:|
        server_session.delete(key)
        login_with_login_code(user, created_account: existing_user.nil?)
      end
      on_failed_policy(:new_account_available) { render json: invalid_login_code }
      on_failed_policy(:can_register_new_account) do
        render json: { error: I18n.t("login.new_registrations_disabled") }
      end
      on_failed_policy(:can_register_from_ip) do
        render json: login_code_registration_ip_limit_error
      end
      on_failed_policy(:required_username_provided) do
        render json: { error: I18n.t("login.missing_username") }
      end
      on_failed_policy(:username_allowed) do
        render json: { error: I18n.t("login.reserved_username") }
      end
      on_failed_policy(:required_fields_provided) do
        render json: { error: I18n.t("login.missing_user_field") }
      end
      on_failed_policy(:required_full_name_provided) do
        render json: { error: I18n.t("login.missing_full_name") }
      end
      on_model_errors(:user) { |user| render json: login_code_signup_error(user) }
      on_failed_contract do |contract|
        render json: { error: contract.errors.full_messages.join(". ") }
      end
      on_failure { render json: invalid_login_code }
    end
  end

  def verified_login_code_signup_proof
    {}
  end

  def verified_login_code_signup_proof_for(token)
    return if token !~ /\A[0-9a-f]{64}\z/

    server_session["#{LOGIN_CODE_SIGNUP_KEY_PREFIX}#{token}"]
  end

  def signup_user_fields_missing?
    params[:user_fields].blank? && UserField.required.where(show_on_signup: true).exists?
  end

  def signup_full_name_missing?
    params[:name].blank? && Site.full_name_required_for_signup
  end

  def registration_via_login_code_open?
    SiteSetting.allow_new_registrations && !SiteSetting.invite_only &&
      !SiteSetting.require_invite_code
  end

  def login_code_second_factor_info(user)
    response = { second_factor_required: true }

    if user.totp_or_backup_codes_enabled?
      response[:totp_enabled] = user.totp_enabled?
      response[:backup_codes_enabled] = user.backup_codes_enabled?
    end

    if user.security_keys_enabled?
      DiscourseWebauthn.stage_challenge(user, server_session)
      response.merge!(
        DiscourseWebauthn.allowed_credentials(user, server_session).merge(
          security_key_required: true,
        ),
      )
    end

    response
  end

  def missing_second_factor_params?
    params[:second_factor_token].blank?
  end

  def login_with_login_code(user, created_account: false, redirect_url: nil)
    raise Discourse::ReadOnly if @staff_writes_only_mode && !user.staff?

    if login_not_approved_for?(user)
      render json: { pending_approval: true }
    elsif payload = login_error_check(user)
      render json: payload
    elsif created_account
      session.delete(ACTIVATE_USER_KEY)
      user.update_timezone_if_missing(params[:timezone])
      log_on_user(user, replay_anonymous_action: true)
      Auth::SessionConfirmation.mark_fresh_login!(request, user)
      complete_login_code_authentication(user)
      render json:
               success_json.merge(
                 account_created: true,
                 user: serialize_data(user, UserSerializer, root: false),
                 can_upload_avatar:
                   user.in_any_groups?(SiteSetting.uploaded_avatars_allowed_groups_map),
                 # A pending provider handoff takes precedence, since an external
                 # site is waiting on the answer. Reading it unconditionally also
                 # consumes the cookie, so a caller-supplied redirect can't leave
                 # a signed payload behind to be replayed on a later login.
                 redirect_url: deferred_sso_provider_url || redirect_url,
               )
    else
      response = login(user, redirect_url:)
      complete_login_code_authentication(user)
      response
    end
  end

  def request_invite_login_code
    Invite::RequestEmailCode.call(
      service_params.deep_merge(ip_address: request.remote_ip),
    ) do |result|
      on_success { render json: success_json }
      on_failed_policy(:can_register_from_ip) do
        render json: login_code_registration_ip_limit_error
      end
      on_failed_contract do |contract|
        render json: failed_json.merge(errors: contract.errors.full_messages), status: :bad_request
      end
      on_failure { render json: success_json }
    end
  end

  def login_code_verification_params
    invite = login_code_invite
    email = invite&.email.presence || params[:email]

    service_params.deep_merge(params: params.to_unsafe_h.merge(email:))
  end

  # Login code requests must resolve the invite from the same normalised key the
  # invite services validate, otherwise the per-address rate limit can be keyed
  # to a different address (or skipped) than the one the code is mailed to.
  def login_code_invite
    invite_key = params[:invite_key].to_s.strip
    Invite.find_by(invite_key:) if invite_key.present?
  end

  def process_verified_invite_login_code(matched_user)
    if matched_user
      return render json: login_not_approved if login_not_approved_for?(matched_user)
      if payload = login_error_check(matched_user)
        return render json: payload
      end
    end

    if matched_user.nil? && (signup_user_fields_missing? || signup_full_name_missing?)
      return(
        render json: {
                 user_fields_required: signup_user_fields_missing?,
                 name_required: signup_full_name_missing?,
               }
      )
    end

    Invite::RedeemWithEmailCode.call(
      login_code_verification_params.deep_merge(ip_address: request.remote_ip),
    ) do |result|
      on_success do |invite:, user:, existing_user:|
        login_with_login_code(
          user,
          created_account: existing_user.nil?,
          redirect_url: invite_login_code_redirect(invite, user),
        )
      end
      on_failed_policy(:can_register_new_account) do
        render json: { error: I18n.t("login.new_registrations_disabled") }
      end
      on_failed_policy(:can_register_from_ip) do
        render json: login_code_registration_ip_limit_error
      end
      on_failed_policy(:required_fields_provided) do
        render json: { error: I18n.t("login.missing_user_field") }
      end
      on_failed_policy(:required_full_name_provided) do
        render json: { error: I18n.t("login.missing_full_name") }
      end
      on_failed_policy(:required_username_provided) do
        render_signup_username_required(
          result[:params].email,
          invite: result[:invite],
          login_code: result[:login_code],
        )
      end
      on_failed_policy(:username_allowed) do
        render json: { username_errors: [I18n.t("login.reserved_username")] }
      end
      on_model_errors(:user) { |user| render json: login_code_account_error(user) }
      on_model_not_found(:user) do |model_result|
        if model_result.exception.is_a?(ActiveRecord::RecordInvalid)
          render json: login_code_account_error(model_result.exception.record)
        elsif model_result.exception.is_a?(Invite::UserExists)
          render json: { error: model_result.exception.message }
        else
          render json: invalid_login_code
        end
      end
      on_failed_contract do |contract|
        render json: failed_json.merge(errors: contract.errors.full_messages), status: :bad_request
      end
      on_failure { render json: invalid_login_code }
    end
  end

  def invite_login_code_redirect(invite, user)
    topic = invite.topics.first
    topic && user.guardian.can_see?(topic) ? path(topic.relative_url) : path("/")
  end

  def render_signup_username_required(email, invite: nil, login_code: nil, signup_context: nil)
    generated_username =
      invite.nil? && login_code.present? &&
        email_login_code_username_mode(email, signup_context) == :generated
    username =
      if generated_username
        generated_signup_username(email)
      else
        UserNameSuggester.suggest(email, allow_generic_fallback: false) ||
          RandomUsernameGenerator.generate
      end
    username = nil if UserNameSuggester.generic_username?(username)
    generated_username = false if username.blank?

    if generated_username
      store_generated_username_signup(login_code, email, username, signup_context)
    end
    store_login_code_username_step(login_code) if login_code

    trust_level = invite ? SiteSetting.default_invitee_trust_level : SiteSetting.default_trust_level
    group_ids =
      Group.desired_trust_level_groups(trust_level) + [Group::AUTO_GROUPS[:logged_in_users]]
    if !SiteSetting.granular_anonymous_and_logged_in_groups_permissions
      group_ids << Group::AUTO_GROUPS[:everyone]
    end
    group_ids.concat(invite.groups.pluck(:id)) if invite

    render json: {
             username_required: true,
             username: username,
             generated_username: generated_username,
             trust_level: trust_level,
             avatar_template: username && User.default_template(username),
             can_upload_avatar:
               group_ids.intersect?(SiteSetting.uploaded_avatars_allowed_groups_map),
             can_edit_avatar:
               !SiteSetting.auth_overrides_avatar &&
                 !SiteSetting.discourse_connect_overrides_avatar,
           }
  end

  def generated_username_signup?(login_code, email, username, signup_context)
    return false if login_code.blank? || username.blank?

    proof = server_session[generated_username_signup_key(login_code.id)]
    proof_matches =
      proof.is_a?(Hash) && proof[:login_code_id] == login_code.id &&
        proof[:email] == email.to_s.strip.downcase && proof[:username] == username.to_s &&
        proof[:signup_context] == signup_context.to_s
    proof_matches && email_login_code_username_mode(email, signup_context) == :generated
  end

  def email_login_code_username_mode(email, signup_context)
    DiscoursePluginRegistry.apply_modifier(
      :email_login_code_username_mode,
      :required,
      email,
      server_session,
      signup_context,
      cookies[:destination_url],
    )
  end

  def generated_signup_username(email)
    GENERATED_USERNAME_ATTEMPTS.times do |attempt|
      username =
        if attempt.zero?
          UserNameSuggester.suggest(email, allow_generic_fallback: false)
        else
          RandomUsernameGenerator.generate(allow_when_disabled: true)
        end
      return username if valid_generated_signup_username?(username, email)
    end

    nil
  end

  def valid_generated_signup_username?(username, email)
    username.present? && UsernameValidator.new(username).valid_format? &&
      !UsernameValidator.clashing_with_existing_route?(username) &&
      User.username_available?(username, email)
  end

  def store_generated_username_signup(login_code, email, username, signup_context)
    expires_in = (login_code.expires_at - Time.zone.now).ceil
    return if expires_in <= 0

    server_session.set(
      generated_username_signup_key(login_code.id),
      {
        login_code_id: login_code.id,
        email: email.to_s.strip.downcase,
        username: username,
        signup_context: signup_context.to_s,
      },
      expires: expires_in,
    )
    ids = Array(server_session[GENERATED_USERNAME_SIGNUP_INDEX_KEY]) | [login_code.id]
    server_session.set(GENERATED_USERNAME_SIGNUP_INDEX_KEY, ids, expires: ServerSession.expiry)
  end

  # Lets the username step roll random usernames on login-required sites. Only
  # reached once the code has matched, so the visitor owns the email.
  def store_login_code_username_step(login_code)
    expires_in = (login_code.expires_at - Time.zone.now).ceil
    return if expires_in <= 0

    server_session.set(LOGIN_CODE_USERNAME_STEP_KEY, true, expires: expires_in)
  end

  def generated_username_signup_key(login_code_id)
    "#{GENERATED_USERNAME_SIGNUP_KEY_PREFIX}#{login_code_id}"
  end

  def complete_login_code_authentication(user)
    Array(server_session[GENERATED_USERNAME_SIGNUP_INDEX_KEY]).each do |login_code_id|
      server_session.delete(generated_username_signup_key(login_code_id))
    end
    server_session.delete(GENERATED_USERNAME_SIGNUP_INDEX_KEY)
    DiscourseEvent.trigger(:email_login_code_authenticated, user, server_session)
  end

  # A pending provider handoff would redirect as soon as the session exists,
  # skipping the pending avatar upload, so the client follows the URL once
  # signup is finished (as account activation does). Consumes the
  # payload so a later login isn't sent through a handoff it didn't start.
  def deferred_sso_provider_url
    return if !SiteSetting.enable_discourse_connect_provider

    payload = cookies.delete(:sso_payload)
    return if payload.blank?

    "#{session_sso_provider_url}?#{payload}"
  end

  def invalid_login_code
    { error: I18n.t("email_login_code.invalid_code") }
  end

  def login_code_registration_ip_limit_error
    {
      error:
        I18n.t(
          "activerecord.errors.models.user.attributes.ip_address.max_new_accounts_per_registration_ip",
        ),
    }
  end

  def login_code_signup_error(user)
    response = { error: user.errors.full_messages.join(". ") }
    password_errors = user.user_password&.errors&.full_messages_for(:password)
    response[:password_error] = password_errors.join(". ") if password_errors.present?
    response
  end

  def login_code_account_error(user)
    if user.errors[:username].present?
      return { username_errors: user.errors.full_messages_for(:username) }
    end

    ip_error =
      user.errors.find do |error|
        error.attribute == :ip_address &&
          error.type.in?(%i[blocked max_new_accounts_per_registration_ip])
      end

    ip_error ? { error: ip_error.message } : invalid_login_code
  end

  def invalid_credentials
    render json: { error: I18n.t("login.incorrect_username_email_or_password") }
  end

  def login_not_approved
    { error: I18n.t("login.not_approved") }
  end

  def not_activated(user)
    session[ACTIVATE_USER_KEY] = user.id
    render json: {
             error: I18n.t("login.not_activated"),
             reason: "not_activated",
             sent_to_email: user.find_email || user.email,
             current_email: user.email,
           }
  end

  def not_allowed_from_ip_address(user)
    { error: I18n.t("login.not_allowed_from_ip_address", username: user.username) }
  end

  def admin_not_allowed_from_ip_address(user)
    { error: I18n.t("login.admin_not_allowed_from_ip_address", username: user.username) }
  end

  def failed_to_login(user)
    { error: user.suspended_message, reason: "suspended" }
  end

  def login(user, passkey_login: false, second_factor_auth_result: nil, redirect_url: nil)
    session.delete(ACTIVATE_USER_KEY)
    user.update_timezone_if_missing(params[:timezone])
    log_on_user(user, replay_anonymous_action: true)
    Auth::SessionConfirmation.mark_fresh_login!(request, user)

    if payload = cookies.delete(:sso_payload)
      confirmed_2fa_during_login =
        passkey_login ||
          (
            second_factor_auth_result&.ok && second_factor_auth_result.used_2fa_method.present? &&
              second_factor_auth_result.used_2fa_method != UserSecondFactor.methods[:backup_codes]
          )
      sso_provider(payload, confirmed_2fa_during_login)
    elsif redirect_url
      render json: success_json.merge(redirect_url:)
    else
      render_serialized(user, UserSerializer)
    end
  end

  def rate_limit_login
    RateLimiter.new(
      nil,
      "login-hr-#{request.remote_ip}",
      SiteSetting.max_logins_per_ip_per_hour,
      1.hour,
    ).performed!

    RateLimiter.new(
      nil,
      "login-min-#{request.remote_ip}",
      SiteSetting.max_logins_per_ip_per_minute,
      1.minute,
    ).performed!
  end

  def render_sso_error(status:, text:)
    @sso_error = text
    render status: status, layout: "no_ember"
  end

  # extension to allow plugins to customize the SSO URL
  def sso_url(sso)
    sso.to_url
  end

  # the invite_key will be present if set in InvitesController
  # when the user continues from an /invites/xxxx page; however we do
  # not want to complete the SSO process of creating a user
  # and redeeming the invite if the invite is not redeemable or
  # for the wrong user
  def validate_invitation!(sso)
    # the invite key is only good for one attempt, otherwise a failure would
    # block every later login instead of letting the user retry from the invite page
    invite_key = server_session[DISCOURSE_CONNECT_INVITE_KEY]
    return if invite_key.blank?
    server_session.delete(DISCOURSE_CONNECT_INVITE_KEY)

    base_url = Discourse.base_url
    site_name = SiteSetting.title

    unless invite = Invite.find_by(invite_key:)
      raise Invite::ValidationFailed.new(I18n.t("invite.not_found", base_url:))
    end

    if invite.redeemable?
      if invite.is_email_invite? && sso.email != invite.email
        raise Invite::ValidationFailed.new(I18n.t("invite.not_matching_email"))
      end
    elsif invite.expired?
      raise Invite::ValidationFailed.new(I18n.t("invite.expired", base_url:))
    elsif invite.redeemed?
      raise Invite::ValidationFailed.new(I18n.t("invite.not_found_template", site_name:, base_url:))
    end

    invite
  end

  def sso_invite_attributes(sso)
    { username: sso.username, name: sso.name, email: sso.email }
  end

  def redeem_sso_invitation(invite, user, **attributes)
    return unless redeem_invitation(invite, user, **attributes)

    # The verified identity can activate the account without sending an activation email.
    user.activate

    invite_login_code_redirect(invite, user)
  end

  def redeem_invitation(invite, redeeming_user, username:, name:, email:)
    InviteRedeemer.new(
      invite:,
      username:,
      name:,
      ip_address: request.remote_ip,
      session: server_session,
      email:,
      redeeming_user:,
    ).redeem

    # note - more specific errors are handled in the sso_login method
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved => e
    Rails.logger.warn("SSO invite redemption failed: #{e}")
    raise Invite::RedemptionFailed
  end

  def login_sso_user(user, sso: nil)
    connect_verbose_warn do
      "Verbose SSO log: User was logged on #{user.username}\n\n#{sso&.diagnostics}"
    end
    return if user.id == current_user&.id

    log_on_user(user, { authenticated_with_oauth: true }, replay_anonymous_action: true)
    Auth::SessionConfirmation.mark_fresh_login!(request, user)
  end

  def sso_login_return_path(return_path)
    return_path = return_path.to_s
    # Do not redirect back into the DiscourseConnect handshake.
    return path("/") if return_path.include?(path("/session/sso"))
    return path("/") if return_path.match?(/[\\[:cntrl:]]/)
    return return_path if return_path.match?(%r{\A/[^/]})

    uri = URI(return_path)
    if (uri.is_a?(URI::HTTP) || uri.scheme.nil?) && uri.hostname.present? &&
         (uri.hostname == Discourse.current_hostname || domain_redirect_allowed?(uri.hostname))
      uri.to_s
    else
      path("/")
    end
  rescue URI::Error
    path("/")
  end

  def domain_redirect_allowed?(hostname)
    allowed_domains = SiteSetting.discourse_connect_allowed_redirect_domains
    return false if allowed_domains.blank?
    return true if allowed_domains.split("|").include?("*")

    allowed_domains.split("|").include?(hostname)
  end

  def password_reset_via_code?(user)
    # Another account's recipient needs a link they can open in their own session.
    UpcomingChanges.enabled_for_user?(:enable_local_logins_via_code, current_user) &&
      (!current_user || current_user == user)
  end

  def enqueue_password_reset_for_user(user)
    limited =
      RateLimiter.new(
        nil,
        "forgot-password-login-day-#{user.username}",
        FORGOT_PASSWORD_EMAIL_LIMIT_PER_DAY,
        1.day,
      ).performed!(raise_error: !SiteSetting.hide_email_address_taken || current_user&.staff?) ==
        false

    if limited
      server_session.delete(:password_reset_code)
      return
    end

    if password_reset_via_code?(user)
      user
        .email_tokens
        .where(scope: [nil, EmailToken.scopes[:password_reset]])
        .update_all(expired: true)
      login_code = EmailLoginCode.generate!(email: user.email, purpose: :password_reset)
      server_session[:password_reset_code] = { login_code_id: login_code.id, user_id: user.id }
      Jobs.enqueue(
        :send_email_login_code,
        to_address: user.email,
        code: login_code.code,
        password_reset: true,
      )
      return
    end

    email_token =
      user.email_tokens.create!(email: user.email, scope: EmailToken.scopes[:password_reset])

    Jobs.enqueue(
      :critical_user_email,
      type: "forgot_password",
      user_id: user.id,
      email_token: email_token.token,
    )
  end
end
