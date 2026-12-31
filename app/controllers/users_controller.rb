# frozen_string_literal: true

class UsersController < ApplicationController
  include LoginSecondFactor

  skip_before_action :authorize_mini_profiler, only: [:avatar]

  requires_login only: %i[
                   username
                   update
                   upload_user_image
                   pick_avatar
                   destroy_user_image
                   destroy
                   check_emails
                   topic_tracking_state
                   preferences
                   create_second_factor_totp
                   enable_second_factor_totp
                   disable_second_factor
                   list_second_factors
                   confirm_session
                   complete_confirm_session_second_factor
                   send_confirm_session_email_code
                   trusted_session
                   update_second_factor
                   create_second_factor_backup
                   select_avatar
                   notification_level
                   revoke_auth_token
                   register_second_factor_security_key
                   create_second_factor_security_key
                   create_passkey
                   register_passkey
                   rename_passkey
                   delete_passkey
                   update_security_key
                   feature_topic
                   clear_featured_topic
                   bookmarks
                   invited
                   check_sso_email
                   check_sso_payload
                   recent_searches
                   reset_recent_searches
                   user_menu_bookmarks
                   user_menu_messages
                   update_primary_email
                   destroy_email
                   badge_title
                   remove_password
                   private_message_topic_tracking_state
                   toggle_anon
                 ]

  skip_before_action :check_xhr,
                     only: %i[
                       show
                       badges
                       password_reset_show
                       password_reset_update
                       update
                       account_created
                       activate_account
                       perform_account_activation
                       avatar
                       my_redirect
                       toggle_anon
                       admin_login
                       confirm_admin
                       email_login
                       summary
                       feature_topic
                       clear_featured_topic
                       bookmarks
                       user_menu_bookmarks
                       user_menu_messages
                     ]

  before_action :check_second_factor_management_session,
                only: %i[
                  create_second_factor_totp
                  enable_second_factor_totp
                  disable_second_factor
                  update_second_factor
                  create_second_factor_backup
                  register_second_factor_security_key
                  create_second_factor_security_key
                  update_security_key
                  create_passkey
                  register_passkey
                  delete_passkey
                ]
  before_action :respond_to_suspicious_request, only: [:create]
  before_action :ensure_random_username_access, only: [:generate_random_username]

  # we need to allow account creation with bad CSRF tokens, if people are caching, the CSRF token on the
  #  page is going to be empty, this means that server will see an invalid CSRF and blow the session
  #  once that happens you can't log in with social
  skip_before_action :verify_authenticity_token, only: [:create]
  skip_before_action :redirect_to_login_if_required,
                     :redirect_to_profile_if_required,
                     only: %i[
                       check_username
                       check_email
                       create
                       account_created
                       activate_account
                       perform_account_activation
                       send_activation_email
                       update_activation_email
                       password_reset_show
                       password_reset_update
                       confirm_email_token
                       email_login
                       admin_login
                       confirm_admin
                       generate_random_username
                     ]
  skip_before_action :redirect_to_profile_if_required, only: %i[show staff_info update]

  before_action :add_noindex_header, only: %i[show summary my_redirect badges]

  allow_in_readonly_mode :admin_login
  allow_in_staff_writes_only_mode :email_login, :password_reset_update

  allow_when_archived :email_login,
                      :password_reset_update,
                      :admin_login,
                      :confirm_email_token,
                      :perform_account_activation,
                      :send_activation_email

  MAX_RECENT_SEARCHES = 5
  CONFIRM_SESSION_EMAIL_CODE_SECOND_FACTOR_FLOW = "confirm_session_email_code"

  def index
  end

  def show(for_card: false)
    guardian.ensure_public_can_see_profiles!

    @user =
      fetch_user_from_params(
        include_inactive: current_user&.staff? || for_card || SiteSetting.show_inactive_accounts,
      )

    user_serializer = nil
    if !current_user&.staff? && !@user.active?
      user_serializer = InactiveUserSerializer.new(@user, scope: guardian, root: "user")
      assign_topic_post_count(user_serializer) if for_card
    elsif !guardian.can_see_profile?(@user)
      user_serializer = HiddenProfileSerializer.new(@user, scope: guardian, root: "user")
      assign_topic_post_count(user_serializer) if for_card
    else
      serializer_class = for_card ? UserCardSerializer : UserSerializer
      user_serializer = serializer_class.new(@user, scope: guardian, root: "user")
      assign_topic_post_count(user_serializer)
    end

    track_visit_to_user_profile if !params[:skip_track_visit] && (@user != current_user)

    # This is a hack to get around a Rails issue where values with periods aren't handled correctly
    # when used as part of a route.
    if params[:external_id] && params[:external_id].ends_with?(".json")
      return render_json_dump(user_serializer)
    end

    respond_to do |format|
      format.html do
        @restrict_fields = guardian.restrict_user_fields?(@user)
        store_preloaded("user_#{@user.username}", MultiJson.dump(user_serializer))
        render :show
      end

      format.json { render_json_dump(user_serializer) }
    end
  end

  def show_card
    show(for_card: true)
  end

  # This route is not used in core, but is used by theme components (e.g. https://meta.discourse.org/t/144479)
  def cards
    guardian.ensure_public_can_see_profiles!

    user_ids = params.require(:user_ids).split(",").map(&:to_i)
    raise Discourse::InvalidParameters.new(:user_ids) if user_ids.length > 50

    users =
      User.where(id: user_ids).includes(
        :user_option,
        :user_stat,
        :default_featured_user_badges,
        :user_profile,
        :card_background_upload,
        :primary_group,
        :flair_group,
        :primary_email,
        :user_status,
      )
    users = users.where(active: true) if !guardian.is_staff?

    users = users.filter { |u| guardian.can_see_profile?(u) }

    preload_fields =
      User.allowed_user_custom_fields(guardian) +
        UserField.all.pluck(:id).map { |fid| "#{User::USER_FIELD_PREFIX}#{fid}" } +
        DiscoursePluginRegistry.user_cards_preloaded_custom_fields
    User.preload_custom_fields(users, preload_fields)
    User.preload_recent_time_read(users)
    DiscoursePluginRegistry.user_cards_preloaders.each do |preloader|
      preloader.call(users, guardian)
    end

    render json: users, each_serializer: UserCardSerializer
  end

  def badges
    raise Discourse::NotFound unless SiteSetting.enable_badges?
    show
  end

  def update
    user = fetch_user_from_params
    guardian.ensure_can_edit!(user)

    # Exclude some attributes that are only for user creation because they have
    # dedicated update routes.
    attributes = user_params.except(:username, :email, :password)

    if params[:user_fields].present?
      attributes[:custom_fields] ||= {}

      fields = UserField.all
      fields = fields.where(editable: true) unless current_user.staff?
      fields.each do |field|
        field_id = field.id.to_s
        next unless params[:user_fields].has_key?(field_id)

        value = clean_custom_field_values(field)
        value = nil if value === "false"
        value = value[0...UserField.max_length] if value

        if value.blank? &&
             (
               field.for_all_users? ||
                 field.on_signup? &&
                   user.custom_fields["#{User::USER_FIELD_PREFIX}#{field_id}"].present?
             )
          return render_json_error(I18n.t("login.missing_user_field"))
        end
        attributes[:custom_fields]["#{User::USER_FIELD_PREFIX}#{field.id}"] = value
      end
    end

    if params[:external_ids].is_a?(ActionController::Parameters) && current_user&.admin? && is_api?
      ensure_external_ids_allowed!

      attributes[:user_associated_accounts] = []

      params[:external_ids].each do |provider_name, provider_uid|
        if provider_name == "discourse_connect"
          unless SiteSetting.enable_discourse_connect
            raise Discourse::InvalidParameters.new(:external_ids)
          end

          attributes[:discourse_connect] = { external_id: provider_uid }

          next
        end

        authenticator = Discourse.enabled_authenticators.find { |a| a.name == provider_name }
        raise Discourse::InvalidParameters.new(:external_ids) if !authenticator&.is_managed?

        attributes[:user_associated_accounts] << {
          provider_name: provider_name,
          provider_uid: provider_uid,
        }
      end
    end

    json_result(
      user,
      serializer: UserSerializer,
      additional_errors: %i[user_profile user_option],
    ) do |u|
      updater = UserUpdater.new(current_user, user)
      updater.update(attributes.permit!)
    end
  end

  def username
    params.require(:new_username)
    raise Discourse::InvalidParameters.new(:new_username) if !params[:new_username].is_a?(String)

    # Fast fail for usernames exceeding hardcoded max length
    if params[:new_username].length > UsernameValidator::MAX_RAW_CHARS
      return render_json_error(I18n.t("user.username.long", count: SiteSetting.max_username_length))
    end

    if clashing_with_existing_route?(params[:new_username]) ||
         (User.reserved_username?(params[:new_username]) && !current_user.admin?)
      return render_json_error(I18n.t("login.reserved_username"))
    end

    user = fetch_user_from_params
    guardian.ensure_can_edit_username!(user)

    result = UsernameChanger.change(user, params[:new_username], current_user)

    if result
      render json: { id: user.id, username: user.username }
    else
      render_json_error(user.errors.full_messages.join(","))
    end
  rescue Discourse::InvalidAccess
    if current_user&.staff?
      render_json_error(I18n.t("errors.messages.auth_overrides_username"))
    else
      render json: failed_json, status: :forbidden
    end
  end

  def check_emails
    user = fetch_user_from_params(include_inactive: true)

    unless user == current_user
      guardian.ensure_can_check_emails!(user)
      StaffActionLogger.new(current_user).log_check_email(user, context: params[:context])
    end

    email, *secondary_emails = user.emails
    unconfirmed_emails = user.unconfirmed_emails

    render json: {
             email: email,
             secondary_emails: secondary_emails,
             unconfirmed_emails: unconfirmed_emails,
             associated_accounts: user.associated_accounts,
           }
  rescue Discourse::InvalidAccess
    render json: failed_json, status: :forbidden
  end

  def check_sso_email
    user = fetch_user_from_params(include_inactive: true)

    guardian.ensure_can_check_sso_email!(user)
    if user != current_user
      StaffActionLogger.new(current_user).log_check_email(user, context: params[:context])
    end

    email = user&.single_sign_on_record&.external_email
    email = I18n.t("user.email.does_not_exist") if email.blank?

    render json: { email: email }
  rescue Discourse::InvalidAccess
    render json: failed_json, status: :forbidden
  end

  def check_sso_payload
    user = fetch_user_from_params(include_inactive: true)

    guardian.ensure_can_check_sso_payload!(user)
    unless user == current_user
      StaffActionLogger.new(current_user).log_check_email(user, context: params[:context])
    end

    payload = user&.single_sign_on_record&.last_payload
    payload = I18n.t("user.email.does_not_exist") if payload.blank?

    render json: { payload: payload }
  rescue Discourse::InvalidAccess
    render json: failed_json, status: :forbidden
  end

  def update_primary_email
    return render json: failed_json, status: :gone if !SiteSetting.enable_secondary_emails

    params.require(:email)

    user = fetch_user_from_params
    guardian.ensure_can_edit_email!(user)

    old_primary = user.primary_email
    return render json: success_json if old_primary.email == params[:email]

    new_primary = user.user_emails.find_by(email: params[:email])
    if new_primary.blank?
      return(
        render json: failed_json.merge(errors: [I18n.t("change_email.doesnt_exist")]),
               status: :precondition_required
      )
    end

    User.transaction do
      old_primary.update!(primary: false)
      new_primary.update!(primary: true)
      DiscourseEvent.trigger(:user_updated, user, %w[email])

      if current_user.staff? && current_user != user
        StaffActionLogger.new(current_user).log_update_email(user)
      else
        UserHistory.create!(action: UserHistory.actions[:update_email], acting_user_id: user.id)
      end
    end

    render json: success_json
  end

  def destroy_email
    return render json: failed_json, status: :gone if !SiteSetting.enable_secondary_emails

    params.require(:email)

    user = fetch_user_from_params
    guardian.ensure_can_edit_email!(user)

    ActiveRecord::Base.transaction do
      if change_requests = user.email_change_requests.where(new_email: params[:email]).presence
        change_requests.destroy_all
      elsif user.user_emails.where(email: params[:email], primary: false).destroy_all.present?
        DiscourseEvent.trigger(:user_updated, user, %w[email])
      else
        return render json: failed_json, status: :precondition_required
      end

      if current_user.staff? && current_user != user
        StaffActionLogger.new(current_user).log_destroy_email(user)
      else
        UserHistory.create(action: UserHistory.actions[:destroy_email], acting_user_id: user.id)
      end
    end

    render json: success_json
  end

  def topic_tracking_state
    user = fetch_user_from_params
    guardian.ensure_can_edit!(user)

    report = TopicTrackingState.report(user)
    serializer = TopicTrackingStateSerializer.new(report, scope: guardian, root: false)

    render json: MultiJson.dump(serializer.as_json[:data])
  end

  def private_message_topic_tracking_state
    user = fetch_user_from_params
    guardian.ensure_can_edit!(user)

    report = PrivateMessageTopicTrackingState.report(user)

    serializer =
      ActiveModel::ArraySerializer.new(
        report,
        each_serializer: PrivateMessageTopicTrackingStateSerializer,
        scope: guardian,
      )

    render json: MultiJson.dump(serializer)
  end

  def badge_title
    params.require(:user_badge_id)

    user = fetch_user_from_params
    guardian.ensure_can_edit!(user)

    user_badge = UserBadge.find_by(id: params[:user_badge_id])
    previous_title = user.title
    if user_badge && user_badge.user == user && user_badge.badge.allow_title?
      user.title = user_badge.badge.display_name
      user.save!

      log_params = {
        details: "title matching badge id #{user_badge.badge.id}",
        previous_value: previous_title,
        new_value: user.title,
      }

      if current_user.staff? && current_user != user
        StaffActionLogger.new(current_user).log_title_change(user, log_params)
      else
        UserHistory.create!(
          log_params.merge(target_user_id: user.id, action: UserHistory.actions[:change_title]),
        )
      end
    else
      user.title = ""
      user.save!

      log_params = { previous_value: previous_title }

      if current_user.staff? && current_user != user
        StaffActionLogger.new(current_user).log_title_revoke(
          user,
          log_params.merge(
            revoke_reason: "user title was same as revoked badge name or custom badge name",
          ),
        )
      else
        UserHistory.create!(
          log_params.merge(target_user_id: user.id, action: UserHistory.actions[:revoke_title]),
        )
      end
    end

    render body: nil
  end

  def preferences
    render body: nil
  end

  def my_redirect
    raise Discourse::NotFound if params[:path] !~ %r{\A[a-zA-Z0-9_\-/]+\z}

    if current_user.blank?
      cookies[:destination_url] = path("/my/#{params[:path]}")
      redirect_to path("/login-preferences")
    else
      redirect_to(path("/u/#{current_user.encoded_username}/#{params[:path]}"))
    end
  end

  def profile_hidden
    render nothing: true
  end

  def summary
    guardian.ensure_public_can_see_profiles!

    @user =
      fetch_user_from_params(
        include_inactive:
          current_user.try(:staff?) || (current_user && SiteSetting.show_inactive_accounts),
      )
    raise Discourse::NotFound unless guardian.can_see_profile?(@user)

    respond_to do |format|
      format.html do
        @restrict_fields = guardian.restrict_user_fields?(@user)
        render :show
      end
      format.json do
        summary_json =
          Discourse
            .cache
            .fetch(summary_cache_key(@user), expires_in: 1.hour) do
              summary = UserSummary.new(@user, guardian)
              serializer = UserSummarySerializer.new(summary, scope: guardian)
              MultiJson.dump(serializer)
            end
        render json: summary_json
      end
    end
  end

  def invited
    if guardian.can_invite_to_forum?
      filter = params[:filter] || "redeemed"
      inviter =
        fetch_user_from_params(
          include_inactive: current_user.staff? || SiteSetting.show_inactive_accounts,
        )
      raise Discourse::NotFound unless guardian.can_see_profile?(inviter)

      can_see_invite_details = guardian.can_see_invite_details?(inviter)

      invites =
        if filter == "pending" && can_see_invite_details
          Invite.includes(:topics, :groups).pending(inviter)
        elsif filter == "expired" && can_see_invite_details
          Invite.includes(:topics, :groups).expired(inviter)
        elsif filter == "redeemed"
          Invite.redeemed_users(inviter)
        else
          Invite.none
        end

      invites = invites.offset(params[:offset].to_i || 0).limit(SiteSetting.invites_per_page)

      show_emails = guardian.can_see_invite_emails?(inviter)
      if params[:search].present? && invites.present?
        filter_sql = "(LOWER(users.username) LIKE :filter)"
        filter_sql =
          "(LOWER(invites.email) LIKE :filter) or (LOWER(users.username) LIKE :filter)" if show_emails
        invites = invites.where(filter_sql, filter: "%#{params[:search].downcase}%")
      end

      pending_count = can_see_invite_details ? Invite.pending(inviter).reorder(nil).count.to_i : 0
      expired_count = can_see_invite_details ? Invite.expired(inviter).reorder(nil).count.to_i : 0
      redeemed_count = Invite.redeemed_users(inviter).reorder(nil).count.to_i

      render json:
               MultiJson.dump(
                 InvitedSerializer.new(
                   OpenStruct.new(
                     invite_list: invites.to_a,
                     show_emails: show_emails,
                     inviter: inviter,
                     type: filter,
                     counts: {
                       pending: pending_count,
                       expired: expired_count,
                       redeemed: redeemed_count,
                       total: pending_count + expired_count,
                     },
                   ),
                   scope: guardian,
                   root: false,
                 ),
               )
    elsif current_user&.staff?
      message =
        if SiteSetting.enable_discourse_connect
          I18n.t("invite.disabled_errors.discourse_connect_enabled")
        end

      render_invite_error(message)
    else
      render_json_error(I18n.t("invite.disabled_errors.invalid_access"))
    end
  end

  def render_available_true(username = nil)
    result = { available: true }
    result[:avatar_template] = User.default_template(username) if username
    render json: result
  end

  def changing_case_of_own_username(target_user, username)
    target_user && username.downcase == target_user.username.downcase
  end

  # Used for checking availability of a username and will return suggestions
  # if the username is not available.
  def check_username
    # Anonymous callers are only ever running signup, so once local registration
    # is closed the endpoint would just be a username-existence oracle.
    if !current_user &&
         (!SiteSetting.allow_new_registrations || SiteSetting.enable_discourse_connect)
      raise Discourse::InvalidAccess
    end

    # The check is advisory and `create` re-validates, so a throttled caller gets
    # an optimistic answer rather than an error that blocks the signup form.
    begin
      RateLimiter.new(current_user, "check-username-#{request.remote_ip}", 60, 1.minute).performed!
    rescue RateLimiter::LimitExceeded
      return render_available_true
    end

    if !params[:username].present?
      params.require(:username) if !params[:email].present?
      return render(json: success_json)
    end
    raise Discourse::InvalidParameters.new(:username) if !params[:username].is_a?(String)
    if UsernameValidator.oversized_raw_length?(params[:username])
      return render(json: { errors: [UsernameValidator.length_error] })
    end
    username = params[:username].unicode_normalize

    target_user = user_from_params_or_current_user

    # The special case where someone is changing the case of their own username
    return render_available_true(username) if changing_case_of_own_username(target_user, username)

    checker = UsernameCheckerService.new(allow_reserved_username: current_user&.admin?)
    email = target_user&.email
    if !email && !SiteSetting.hide_email_address_taken?
      email = params.permit(:email)[:email]
      raise ActionController::ParameterMissing, :email if params.key?(:email) && email.nil?
    end
    result = checker.check_username(username, email)
    result[:avatar_template] = User.default_template(username) if result[:available]
    render json: result
  end

  def generate_random_username
    RateLimiter.new(nil, "random-username-#{request.remote_ip}", 20, 1.minute).performed!

    username = RandomUsernameGenerator.generate
    # The word lists are admin-editable, so they can end up unusable (e.g. once
    # unicode usernames are turned back off) while the feature is still on.
    if username.blank?
      return(
        render json: failed_json.merge(errors: [I18n.t("random_username.unavailable")]),
               status: :unprocessable_entity
      )
    end

    # Keep a chosen avatar intact. Otherwise return the avatar derived from the
    # suggestion so account-setup screens can update their preview immediately.
    avatar_template =
      if current_user&.uploaded_avatar_id
        current_user.avatar_template
      else
        User.default_template(username)
      end

    render json: { username:, avatar_template: }
  end

  def check_email
    RateLimiter.new(nil, "check-email-#{request.remote_ip}", 10, 1.minute).performed!

    email = Email.downcase((params[:email] || "").strip)

    return render json: success_json if email.blank? || SiteSetting.hide_email_address_taken?

    if !EmailAddressValidator.valid_value?(email)
      error = User.new.errors.full_message(:email, I18n.t(:"user.email.invalid"))
      return render json: failed_json.merge(errors: [error])
    end

    if !EmailValidator.allowed?(email)
      error = User.new.errors.full_message(:email, I18n.t(:"user.email.not_allowed"))
      return render json: failed_json.merge(errors: [error])
    end

    if ScreenedEmail.should_block?(email)
      error = User.new.errors.full_message(:email, I18n.t(:"user.email.blocked"))
      return render json: failed_json.merge(errors: [error])
    end

    existing_user = User.find_by_email(email)
    if existing_user && !existing_user.staged?
      error = User.new.errors.full_message(:email, I18n.t(:"errors.messages.taken"))
      return render json: failed_json.merge(errors: [error])
    end

    if !existing_user && SiteSetting.normalize_emails? &&
         UserEmail.find_by_normalized(email).present?
      error = User.new.errors.full_message(:email, I18n.t(:"user.email.alias_taken"))
      return render json: failed_json.merge(errors: [error])
    end

    render json: success_json
  end

  def user_from_params_or_current_user
    return current_user if !params[:for_user_id]
    return User.find(params[:for_user_id]) if current_user&.staff?

    if current_user&.id == params[:for_user_id].to_i
      guardian.ensure_can_edit_username!(current_user)
    end
    current_user
  end

  def create
    raise Discourse::InvalidAccess if current_user && !is_api?

    params.require(:email)
    params.require(:username)
    raise Discourse::InvalidParameters.new(:username) if !params[:username].is_a?(String)
    params.require(:invite_code) if SiteSetting.require_invite_code
    params.permit(:user_fields)
    params.permit(:external_ids)

    if SiteSetting.enable_discourse_connect && !is_api?
      return fail_with("login.new_registrations_disabled_discourse_connect")
    end
    if error = UserCreator.registration_error(invite_code: params[:invite_code])
      return fail_with(error)
    end

    if params[:password] && params[:password].length > User.max_password_length
      return fail_with("login.password_too_long")
    end

    if params[:username].length > UsernameValidator::MAX_RAW_CHARS
      message =
        User.new.errors.full_message(
          :username,
          I18n.t("user.username.long", count: SiteSetting.max_username_length),
        )
      return render json: { success: false, message: message }
    end

    return fail_with("login.email_too_long") if params[:email].length > 254 + 1 + 253

    if clashing_with_existing_route?(params[:username]) ||
         User.reserved_username?(params[:username])
      return fail_with("login.reserved_username")
    end

    params[:locale] ||= I18n.locale unless current_user

    new_user_params =
      if current_user&.admin? && is_api?
        user_params.except(:timezone)
      else
        user_params.except(:timezone, :title, :primary_group_id, :flair_group_id)
      end

    if params[:external_ids].is_a?(ActionController::Parameters) && current_user&.admin? && is_api?
      ensure_external_ids_allowed!
    end

    email = new_user_params[:email].strip.downcase
    staged_user = User.where(staged: true).with_email(email).first

    if staged_user
      staged_user.with_lock do
        if staged_user.staged? && staged_user.email == email
          create_user_from_params(staged_user, new_user_params, signup_email: email)
        else
          fail_with("login.something_already_taken")
        end
      end
    else
      create_user_from_params(User.new, new_user_params)
    end
  rescue ActiveRecord::StatementInvalid
    render json: { success: false, message: I18n.t("login.something_already_taken") }
  end

  def password_reset_show
    expires_now
    token = params[:token]

    password_reset_find_user(token, committing_change: false)

    if !@error
      security_params = {
        is_developer: UsernameCheckerService.is_developer?(@user.email),
        admin: @user.admin?,
        second_factor_required: @user.totp_enabled?,
        security_key_required: @user.security_keys_enabled?,
        backup_enabled: @user.backup_codes_enabled?,
        multiple_second_factor_methods: @user.has_multiple_second_factor_methods?,
        has_connected_apps: @user.has_connected_apps?,
      }
    end

    respond_to do |format|
      format.html do
        return render "password_reset", layout: "no_ember" if @error

        DiscourseWebauthn.stage_challenge(@user, server_session)
        store_preloaded(
          "password_reset",
          MultiJson.dump(
            security_params.merge(DiscourseWebauthn.allowed_credentials(@user, server_session)),
          ),
        )

        render "password_reset"
      end

      format.json do
        return render json: { message: @error } if @error

        DiscourseWebauthn.stage_challenge(@user, server_session)
        render json:
                 security_params.merge(DiscourseWebauthn.allowed_credentials(@user, server_session))
      end
    end
  end

  def remove_password
    RateLimiter.new(nil, "remove-password-hr-#{request.remote_ip}", 6, 1.hour).performed!
    RateLimiter.new(nil, "remove-password-min-#{request.remote_ip}", 3, 1.hour).performed!

    user = fetch_user_from_params
    guardian.ensure_can_edit!(user)
    RateLimiter.new(user, "remove-password-hr", 6, 1.hour, apply_limit_to_staff: true).performed!

    raise Discourse::NotFound if !user || !user.user_password
    raise Discourse::InvalidAccess if !session_is_trusted?

    user.remove_password

    render json: success_json
  end

  def password_reset_update
    expires_now

    token = params[:token]

    password_reset_find_user(token, committing_change: true)
    rate_limit_second_factor!(@user)

    raise Discourse::ReadOnly if @staff_writes_only_mode && !@user&.staff?

    if @user
      if !server_session["second-factor-#{token}"]
        second_factor_authentication_result =
          @user.authenticate_second_factor(params, server_session)
        if !second_factor_authentication_result.ok
          user_error_key =
            (
              if second_factor_authentication_result.reason == "invalid_security_key"
                :user_second_factors
              else
                :security_keys
              end
            )
          @user.errors.add(user_error_key, :invalid)
          @error = second_factor_authentication_result.error
        else
          # this must be set because the first call we authenticate e.g. TOTP, and we do
          # not want to re-authenticate on the second call to change the password as this
          # will cause a TOTP error saying the code has already been used
          server_session["second-factor-#{token}"] = true
        end
      end

      if @invalid_password =
           params[:password].blank? || params[:password].size > User.max_password_length
        @user.errors.add(:password, :invalid)
      end

      # if we have run into no errors then the user is a-ok to
      # change the password
      if @user.errors.empty?
        @user.update_timezone_if_missing(params[:timezone]) if params[:timezone]
        @user.password = params[:password]
        @user.password_required!
        @user.revoke_connected_apps_on_password_change =
          ActiveModel::Type::Boolean.new.cast(params[:revoke_connected_apps])

        if @user.save
          Invite.invalidate_for_email(@user.email) # invite link can't be used to log in anymore
          server_session.delete("password-#{token}")
          server_session.delete("second-factor-#{token}")

          if SiteSetting.delete_associated_accounts_on_password_reset
            @user.user_associated_accounts.destroy_all
          end

          history_details =
            @user
              .revoked_connected_apps
              &.select { |_, count| count > 0 }
              &.map { |type, count| "revoked_#{type}: #{count}" }
              &.join("\n")
              .presence

          UserHistory.create!(
            target_user: @user,
            acting_user: @user,
            action: UserHistory.actions[:change_password],
            details: history_details,
          )

          reset_csrf_token(request)
          logon_after_password_reset
        end
      end
    end

    respond_to do |format|
      format.html do
        return render "password_reset", layout: "no_ember" if @error

        DiscourseWebauthn.stage_challenge(@user, server_session)

        security_params = {
          is_developer: UsernameCheckerService.is_developer?(@user.email),
          admin: @user.admin?,
          second_factor_required: @user.totp_enabled?,
          security_key_required: @user.security_keys_enabled?,
          backup_enabled: @user.backup_codes_enabled?,
          multiple_second_factor_methods: @user.has_multiple_second_factor_methods?,
          has_connected_apps: @user.has_connected_apps?,
        }.merge(DiscourseWebauthn.allowed_credentials(@user, server_session))

        store_preloaded("password_reset", MultiJson.dump(security_params))

        return redirect_to(wizard_path) if !@login_error && Wizard.user_requires_completion?(@user)

        render "password_reset"
      end

      format.json do
        if @error || @user&.errors&.any?
          render json: {
                   success: false,
                   message: @error,
                   errors: @user&.errors&.to_hash,
                   friendly_messages: @user&.errors&.full_messages,
                   is_developer: UsernameCheckerService.is_developer?(@user&.email),
                   admin: @user&.admin?,
                 }
        else
          render json: {
                   success: true,
                   message: @success,
                   requires_approval: !Guardian.new(@user).can_access_forum?,
                   login_error: @login_error,
                   redirect_to:
                     !@login_error && Wizard.user_requires_completion?(@user) ? wizard_path : nil,
                 }
        end
      end
    end
  end

  def confirm_email_token
    expires_now
    confirm_signup_token(params[:token])
    render json: success_json
  end

  def logon_after_password_reset
    message =
      if !Guardian.new(@user).can_access_forum?
        @requires_approval = true
        "password_reset.success_unapproved"
      elsif ScreenedIpAddress.block_admin_login?(@user, request.remote_ip)
        @login_error = I18n.t("login.admin_not_allowed_from_ip_address", username: @user.username)
        "password_reset.success_unapproved"
      else
        log_on_user(@user, replay_anonymous_action: true)
        Auth::SessionConfirmation.mark_fresh_login!(request, @user)
        "password_reset.success"
      end

    @success = I18n.t(message)
  end

  def admin_login
    return redirect_to(path("/")) if current_user

    if request.put? && params[:email].present?
      RateLimiter.new(nil, "admin-login-hr-#{request.remote_ip}", 6, 1.hour).performed!
      RateLimiter.new(nil, "admin-login-min-#{request.remote_ip}", 3, 1.minute).performed!

      if user = User.real.admins.with_email(params[:email]).first
        email_token =
          user.email_tokens.create!(email: user.email, scope: EmailToken.scopes[:email_login]).token
        email_token += "?safe_mode=no_plugins,no_themes" if params["use_safe_mode"]
        Jobs.enqueue(:critical_user_email, type: "admin_login", user_id: user.id, email_token:)
      end

      # NOTE: we don't check for `readonly` mode here because it might leak information about whether
      # an email address is a registered admin account.

      @message = I18n.t("admin_login.acknowledgement", email: params[:email])
    end

    render layout: "no_ember"
  rescue RateLimiter::LimitExceeded
    @message = I18n.t("rate_limiter.slow_down")
    render layout: "no_ember"
  end

  def email_login
    raise Discourse::NotFound if !SiteSetting.enable_local_logins_via_email
    return redirect_to path("/") if current_user

    expires_now
    params.require(:login)

    RateLimiter.new(nil, "email-login-hour-#{request.remote_ip}", 6, 1.hour).performed!
    RateLimiter.new(nil, "email-login-min-#{request.remote_ip}", 3, 1.minute).performed!
    login_key = Digest::SHA256.hexdigest(User.normalize_username(params[:login].to_s.strip).to_s)
    RateLimiter.new(nil, "email-login-param-hour-#{login_key}", 6, 1.hour).performed!
    RateLimiter.new(nil, "email-login-param-min-#{login_key}", 3, 1.minute).performed!

    user = User.real.find_by_username_or_email(params[:login])
    user_presence = user.present? && !user.staged

    if user
      hourly_limit =
        RateLimiter.new(nil, "email-login-hour-#{user.id}", 6, 1.hour).performed!(
          raise_error: !SiteSetting.hide_email_address_taken,
        )
      minute_limit =
        RateLimiter.new(nil, "email-login-min-#{user.id}", 3, 1.minute).performed!(
          raise_error: !SiteSetting.hide_email_address_taken,
        )

      raise Discourse::ReadOnly if @staff_writes_only_mode && !user.staff?

      if user_presence && hourly_limit != false && minute_limit != false
        DiscourseEvent.trigger(:before_email_login, user)

        email_token =
          User.transaction do
            user.lock!
            user.email_tokens.create!(email: user.email, scope: EmailToken.scopes[:email_login])
          end

        Jobs.enqueue(
          :critical_user_email,
          type: "email_login",
          user_id: user.id,
          email_token: email_token.token,
        )
      end
    end

    json = success_json
    json[:hide_taken] = SiteSetting.hide_email_address_taken
    json[:user_found] = user_presence unless SiteSetting.hide_email_address_taken
    render json: json
  rescue RateLimiter::LimitExceeded
    render_json_error(I18n.t("rate_limiter.slow_down"))
  end

  def toggle_anon
    return render json: failed_json, status: :forbidden unless SiteSetting.allow_anonymous_mode

    target =
      with_authenticated_session do |identity|
        user = identity == current_user ? AnonymousShadowCreator.get(identity) : identity
        next unless user&.active? && !user.suspended?

        log_on_user(user, { anonymous_mode_exchange: identity })
        user
      end

    if target
      render json: success_json
    else
      render json: failed_json, status: :forbidden
    end
  end

  def account_created
    if current_user.present?
      if SiteSetting.enable_discourse_connect_provider && payload = cookies.delete(:sso_payload)
        return redirect_to(session_sso_provider_url + "?" + payload)
      elsif destination_url = cookies.delete(:destination_url)
        return redirect_to(destination_url, allow_other_host: true)
      else
        return redirect_to(path("/"))
      end
    end

    @custom_body_class = "static-account-created"
    @message = server_session["user_created_message"] || I18n.t("activation.missing_session")
    @account_created = { message: @message, show_controls: false }

    if session_user_id = session[SessionController::ACTIVATE_USER_KEY]
      if user = User.where(id: session_user_id.to_i).first
        if !user.active?
          @account_created[:username] = user.username
          @account_created[:email] = user.email
          @account_created[:show_controls] = !user.from_staged?
        end
      end
    end

    store_preloaded("accountCreated", MultiJson.dump(@account_created))
    expires_now

    respond_to do |format|
      format.html { render "default/empty" }
      format.json { render json: success_json }
    end
  end

  def activate_account
    expires_now

    raise Discourse::NotFound if current_user.present?

    respond_to do |format|
      format.html { render "default/empty" }
      format.json { render json: success_json }
    end
  end

  def perform_account_activation
    raise Discourse::InvalidAccess.new if honeypot_or_challenge_fails?(params)
    raise Discourse::NotFound if current_user.present?

    if @user = confirm_signup_token(params[:token])
      if ScreenedIpAddress.block_admin_login?(@user, request.remote_ip)
        return(
          render_json_error(
            I18n.t("login.admin_not_allowed_from_ip_address", username: @user.username),
            status: 403,
          )
        )
      end

      # Log in the user unless they need to be approved or have a second factor
      if !Guardian.new(@user).can_access_forum?
        @needs_approval = true
      elsif @user.requires_second_factor_for_login?
        @redirect_to = path("/login")
      else
        @user.enqueue_welcome_message("welcome_user") if @user.send_welcome_message
        log_on_user(@user, replay_anonymous_action: true)
        Auth::SessionConfirmation.mark_fresh_login!(request, @user)

        # invites#perform_accept_invitation already sets destination_url, but
        # sometimes it is lost (user changes browser, uses incognito, etc)
        #
        # The code below checks if the user was invited and redirects them to
        # the topic they were originally invited to.
        destination_url = cookies.delete(:destination_url)
        if destination_url.blank?
          topic =
            Invite
              .joins(:invited_users)
              .find_by(invited_users: { user_id: @user.id })
              &.topics
              &.first

          destination_url = path(topic.relative_url) if @user.guardian.can_see?(topic)
        end

        if Wizard.user_requires_completion?(@user)
          @redirect_to = wizard_path
        elsif destination_url.present?
          @redirect_to = destination_url
        elsif SiteSetting.enable_discourse_connect_provider &&
              payload = cookies.delete(:sso_payload)
          @redirect_to = session_sso_provider_url + "?" + payload
        end
      end
    else
      return render_json_error(I18n.t("activation.already_done"))
    end

    render json:
             success_json.merge(redirect_to: @redirect_to, needs_approval: @needs_approval || false)
  end

  def update_activation_email
    RateLimiter.new(nil, "activate-edit-email-hr-#{request.remote_ip}", 5, 1.hour).performed!

    if params[:username].present?
      username = params[:username].to_s
      RateLimiter.new(
        nil,
        "activate-edit-email-hr-username-#{User.normalize_username(username.strip)}",
        5,
        1.hour,
      ).performed!
      @user = User.find_by_username_or_email(username)
      raise Discourse::InvalidAccess.new if @user.blank?
    elsif user_key = session[SessionController::ACTIVATE_USER_KEY]
      RateLimiter.new(nil, "activate-edit-email-hr-user-key-#{user_key}", 5, 1.hour).performed!
      @user = User.where(id: user_key.to_i).first
    end

    raise Discourse::InvalidAccess.new if @user.blank? || current_user.present?

    User.transaction do
      @user.lock!
      raise Discourse::InvalidAccess.new if @user.active? || @user.from_staged?
      if params[:username].present? && !@user.confirm_password?(params[:password])
        raise Discourse::InvalidAccess.new
      end

      if @user.seen_before? ||
           UserHistory.exists?(
             action: UserHistory.actions[:deactivate_user],
             target_user_id: @user.id,
           )
        raise Discourse::InvalidAccess.new(
                nil,
                nil,
                custom_message: "activation.email_change_not_allowed",
              )
      end

      revoke_approval = SiteSetting.must_approve_users? && @user.approved? && @user.email_confirmed?
      # Automatic approval only holds while the unconfirmed address would still be
      # auto-approved; staff approvals stand.
      auto_approved = SiteSetting.must_approve_users? && @user.auto_approved?

      primary_email = @user.primary_email
      primary_email.email = params[:email]
      primary_email.skip_validate_email = false

      if primary_email.save
        if primary_email.saved_change_to_email? && InvitedUser.exists?(user_id: @user.id)
          raise Discourse::InvalidAccess.new(
                  nil,
                  nil,
                  custom_message: "activation.email_change_not_allowed_after_invite",
                )
        end

        if revoke_approval || (auto_approved && !EmailValidator.can_auto_approve_user?(@user.email))
          @user.revoke_approval!
        end
        @email_token =
          @user.email_tokens.create!(email: @user.email, scope: EmailToken.scopes[:signup])
        EmailToken.enqueue_signup_email(@email_token, to_address: @user.email)
        render json: success_json
      else
        render_json_error(primary_email)
      end
    end
  end

  def send_activation_email
    if current_user.blank? || !current_user.staff?
      RateLimiter.new(nil, "activate-hr-#{request.remote_ip}", 30, 1.hour).performed!
      RateLimiter.new(nil, "activate-min-#{request.remote_ip}", 6, 1.minute).performed!
    end

    raise Discourse::InvalidAccess.new if SiteSetting.must_approve_users?

    @user = User.find_by_username_or_email(params[:username].to_s) if params[:username].present?

    # Authorize before reporting a missing account, otherwise the 403/404 split
    # reveals to non-staff callers whether an email address is registered.
    if !current_user&.staff? &&
         (@user.blank? || @user.id != session[SessionController::ACTIVATE_USER_KEY])
      raise Discourse::InvalidAccess.new
    end

    raise Discourse::NotFound if @user.blank?

    if @user.active && @user.email_confirmed?
      render_json_error(I18n.t("activation.activated"), status: 409)
    else
      @email_token =
        @user.email_tokens.create!(email: @user.email, scope: EmailToken.scopes[:signup])
      EmailToken.enqueue_signup_email(@email_token, to_address: @user.email)
      render body: nil
    end
  end

  SEARCH_USERS_LIMIT = 50

  def search_users
    # the search can specify the parameter term or usernames, term will perform the classic user search algorithm while
    # usernames will perform an exact search on the usernames passed as parameter
    term = params[:term].to_s.strip
    usernames = params[:usernames]&.split(",")&.map { |username| username.downcase.strip }

    topic_id = params[:topic_id].to_i if params[:topic_id].present?
    category_id = params[:category_id].to_i if params[:category_id].present?
    prioritized_user_id = params[:prioritized_user_id].to_i if params[:prioritized_user_id].present?

    topic_allowed_users = params[:topic_allowed_users] || false

    group_names = params[:groups] || []
    group_names << params[:group] if params[:group]
    @groups = Group.where(name: group_names) if group_names.present?

    options = {
      topic_allowed_users: topic_allowed_users,
      searching_user: current_user,
      groups: @groups,
      search_context: params[:search_context],
    }

    options[:include_staged_users] = !!ActiveModel::Type::Boolean.new.cast(
      params[:include_staged_users],
    )
    options[:last_seen_users] = !!ActiveModel::Type::Boolean.new.cast(params[:last_seen_users])
    options[:can_review] = !!ActiveModel::Type::Boolean.new.cast(params[:can_review])

    if limit = fetch_limit_from_params(default: nil, max: SEARCH_USERS_LIMIT)
      options[:limit] = limit
    end

    options[:topic_id] = topic_id if topic_id
    options[:category_id] = category_id if category_id
    options[:prioritized_user_id] = prioritized_user_id if prioritized_user_id

    results =
      if usernames.blank?
        UserSearch.new(term, options).search
      else
        UserSearch
          .new(term, options)
          .scoped_users
          .where(username_lower: usernames)
          .includes(:user_option)
          .limit(limit)
      end
    to_render = serialize_found_users(results)

    # blank term is only handy for in-topic search of users after @
    # we do not want group results ever if term is blank
    groups =
      if (term.present? || usernames.present?) && current_user
        if params[:include_groups] == "true"
          Group.visible_groups(current_user)
        elsif params[:include_mentionable_groups] == "true"
          Group.mentionable(current_user)
        elsif params[:include_messageable_groups] == "true"
          Group.messageable(current_user)
        end
      end

    if groups
      DiscoursePluginRegistry
        .groups_callback_for_users_search_controller_action
        .each do |param_name, block|
        groups = block.call(groups, current_user) if params[param_name.to_s]
      end

      # the plugin registry callbacks above are only evaluated when a param
      # is present matching the name of the callback. Any modifier registered using
      # register_modifier(:groups_for_users_search) will be evaluated without needing the
      # param.
      groups = DiscoursePluginRegistry.apply_modifier(:groups_for_users_search, groups)
      groups =
        if usernames.blank?
          Group.search_groups(term, groups: groups, sort: :auto)
        else
          groups.where("lower(groups.name) IN (?)", usernames).limit(limit)
        end

      if params[:include_groups] == "true" && params[:include_messageable_groups] == "true"
        groups = groups.to_a
        messageable_group_ids =
          if groups.present?
            Group.messageable(current_user).where(id: groups.map(&:id)).pluck(:id).to_set
          else
            Set.new
          end

        to_render[:groups] = groups.map do |m|
          {
            name: m.name,
            full_name: m.full_name,
            messageable:
              messageable_group_ids.include?(m.id) && (!guardian.is_silenced? || m.staff?) &&
                !!DiscoursePluginRegistry.apply_modifier(
                  :guardian_can_send_private_message,
                  target: m,
                  user: current_user,
                ),
          }
        end
      else
        to_render[:groups] = groups.map { |m| { name: m.name, full_name: m.full_name } }
      end
    end

    render json: to_render
  end

  def pick_avatar
    user = fetch_user_from_params
    guardian.ensure_can_edit!(user)

    type = params[:type].presence || "system"
    unless guardian.can_pick_avatar_source?(user, type)
      return render json: failed_json, status: :unprocessable_entity
    end

    case type
    when "associated_account"
      picked = user.user_avatar&.pick_associated_account(params[:associated_account_id])
      return render json: failed_json, status: :unprocessable_entity unless picked
    when "system"
      user.pick_avatar!(nil)
    else
      upload_id = params[:upload_id]
      if type == "current" && upload_id.to_i != user.uploaded_avatar_id
        return render json: failed_json, status: :unprocessable_entity
      end

      upload = Upload.find_by(id: upload_id)

      return render_json_error I18n.t("avatar.missing") if upload.nil?

      guardian.ensure_can_pick_avatar!(user.user_avatar || user.build_user_avatar, upload)

      user.pick_avatar!(upload_id, type: type.to_sym)
    end

    SiteSetting.use_site_small_logo_as_system_avatar = false if user.is_system_user?

    render json: success_json
  end

  def select_avatar
    user = fetch_user_from_params
    guardian.ensure_can_edit!(user)

    unless guardian.can_edit_avatar?(user)
      return render json: failed_json, status: :unprocessable_entity
    end

    url = params[:url]

    if url.blank? || SiteSetting.selectable_avatars_mode == "disabled" ||
         SiteSetting.selectable_avatars.blank?
      return render json: failed_json, status: :unprocessable_entity
    end

    upload = Upload.get_from_url(url)
    unless upload && SiteSetting.selectable_avatars.include?(upload)
      return render json: failed_json, status: :unprocessable_entity
    end

    SiteSetting.use_site_small_logo_as_system_avatar = false if user.is_system_user?

    user.pick_avatar!(upload.id)

    render json: {
             avatar_template: user.avatar_template,
             custom_avatar_template: user.custom_avatar_template,
             uploaded_avatar_id: upload.id,
           }
  end

  def destroy_user_image
    user = fetch_user_from_params
    guardian.ensure_can_edit!(user)

    case params.require(:type)
    when "profile_background"
      user.user_profile.clear_profile_background
    when "card_background"
      user.user_profile.clear_card_background
    else
      raise Discourse::InvalidParameters.new(:type)
    end

    render json: success_json
  end

  def destroy
    @user = fetch_user_from_params
    guardian.ensure_can_delete_user!(@user)

    UserDestroyer.new(current_user).destroy(@user, delete_posts: true, context: params[:context])

    render json: success_json
  end

  def notification_level
    target_user = fetch_user_from_params
    acting_user = current_user

    # the admin should be able to change notification levels
    # on behalf of other users, so we cannot rely on current_user
    # for this case
    if params[:acting_user_id].present? && params[:acting_user_id].to_i != current_user.id
      if current_user.staff?
        acting_user = User.find(params[:acting_user_id])
      else
        @error_message = "error"
        raise Discourse::InvalidAccess
      end
    end

    if params[:notification_level] == "ignore"
      @error_message = "ignore_error"
      guardian.ensure_can_ignore_user!(target_user)
      raise Discourse::InvalidAccess if acting_user == target_user

      expiring_at =
        begin
          Time.zone.parse(params.require(:expiring_at).to_s)
        rescue ArgumentError
          nil
        end
      raise Discourse::InvalidParameters.new(:expiring_at) if expiring_at.nil?

      MutedUser.where(user: acting_user, muted_user: target_user).delete_all
      IgnoredUser.find_or_initialize_by(user: acting_user, ignored_user: target_user).update!(
        expiring_at:,
      )
    elsif params[:notification_level] == "mute"
      @error_message = "mute_error"
      guardian.ensure_can_mute_user!(target_user)
      raise Discourse::InvalidAccess if acting_user == target_user
      IgnoredUser.where(user: acting_user, ignored_user: target_user).delete_all
      MutedUser.find_or_create_by!(user: acting_user, muted_user: target_user)
    elsif params[:notification_level] == "normal"
      MutedUser.where(user: acting_user, muted_user: target_user).delete_all
      IgnoredUser.where(user: acting_user, ignored_user: target_user).delete_all
    else
      return(
        render_json_error(
          I18n.t("notification_level.invalid_value", value: params[:notification_level]),
        )
      )
    end

    render json: success_json
  rescue Discourse::InvalidAccess
    render_json_error(I18n.t("notification_level.#{@error_message}"))
  end

  def read_faq
    if user = current_user
      user.user_stat.read_faq = 1.second.ago
      user.user_stat.save
    end

    render json: success_json
  end

  def recent_searches
    if !SiteSetting.log_search_queries
      return(
        render json: failed_json.merge(error: I18n.t("user_activity.no_log_search_queries")),
               status: :forbidden
      )
    end

    query = SearchLog.where(user_id: current_user.id)

    if current_user.user_option.oldest_search_log_date
      query = query.where("created_at > ?", current_user.user_option.oldest_search_log_date)
    end

    rows =
      query
        .group(:term)
        .order("max(created_at) DESC")
        .limit(MAX_RECENT_SEARCHES)
        .pluck(Arel.sql("term, MAX(created_at)"))

    render json:
             success_json.merge(
               recent_searches: rows.map(&:first),
               # sent alongside the bare terms, which stay for existing callers,
               # so a consumer can order these against a history of its own
               recent_searches_detailed: rows.map { |term, at| { term: term, at: at&.iso8601 } },
             )
  end

  def reset_recent_searches
    current_user.user_option.update!(oldest_search_log_date: 1.second.ago)
    render json: success_json
  end

  def staff_info
    @user = fetch_user_from_params(include_inactive: true)
    guardian.ensure_can_see_staff_info!(@user)

    result = {}

    %W[
      number_of_deleted_posts
      number_of_flags
      number_of_flags_given
      number_of_silencings
      number_of_suspensions
      warnings_received_count
      number_of_rejected_posts
      can_remove_password?
    ].each { |info| result[info.delete_suffix("?")] = @user.public_send(info) }

    render json: result
  end

  def confirm_admin
    @confirmation = AdminConfirmation.find_by_code(params[:token])

    raise Discourse::NotFound unless @confirmation
    unless @confirmation.performed_by.id == (current_user&.id || @confirmation.performed_by.id)
      raise Discourse::InvalidAccess.new
    end

    if request.post?
      @confirmation.email_confirmed!
      @confirmed = true
    end

    respond_to do |format|
      format.json { render json: success_json }
      format.html { render layout: "no_ember" }
    end
  end

  def send_confirm_session_email_code
    if current_user.anonymous? || current_user.is_impersonating || is_api? || is_user_api?
      raise Discourse::InvalidAccess
    end
    raise Discourse::NotFound unless email_code_confirmation_allowed?

    RateLimiter.new(nil, "confirm-session-email-hr-#{request.remote_ip}", 30, 1.hour).performed!
    RateLimiter.new(nil, "confirm-session-email-min-#{request.remote_ip}", 6, 1.minute).performed!
    RateLimiter.new(current_user, "confirm-session-email-user-hr", 6, 1.hour).performed!
    RateLimiter.new(current_user, "confirm-session-email-user-min", 3, 1.minute).performed!

    login_code = Auth::SessionConfirmation.issue_email_code!(request, current_user)
    raise Discourse::InvalidAccess if login_code.nil?

    render json: success_json.merge(email: current_user.email)
  end

  def confirm_session
    if SiteSetting.enable_discourse_connect || !SiteSetting.enable_local_logins
      raise Discourse::NotFound
    end
    if current_user.anonymous? || current_user.is_impersonating || is_api? || is_user_api?
      raise Discourse::InvalidAccess
    end

    if confirm_server_session
      render json: success_json
    else
      render json:
               failed_json.merge(
                 error: @confirm_session_error || I18n.t("login.incorrect_password_or_passkey"),
               )
    end
  rescue ::DiscourseWebauthn::SecurityKeyError => err
    render_json_error(err.message, status: 401)
  end

  def complete_confirm_session_second_factor
    if current_user.anonymous? || current_user.is_impersonating || is_api? || is_user_api?
      raise Discourse::InvalidAccess
    end
    raise Discourse::NotFound unless email_code_confirmation_allowed?

    user, payload, =
      complete_login_second_factor!(flow: CONFIRM_SESSION_EMAIL_CODE_SECOND_FACTOR_FLOW)
    raise Discourse::NotFound if user.staged?
    raise Discourse::ReadOnly if @staff_writes_only_mode && !user.staff?

    token = Auth::SessionConfirmation.browser_token(request, current_user)
    if current_user.id != user.id || token&.id != payload[:token_id] ||
         !current_user.email.casecmp?(payload[:email].to_s) || user.suspended?
      raise Discourse::InvalidAccess
    end

    unless Auth::SessionConfirmation.mark_confirmed!(request, current_user, local: true)
      raise Discourse::InvalidAccess
    end

    render json: { redirect_url: payload.fetch(:origin) }
  end

  def trusted_session
    if session_is_trusted?
      render json: success_json
    else
      webauthn_supported =
        params.key?(:webauthn_supported) ? params[:webauthn_supported].to_s == "true" : true
      render json: failed_json.merge(methods: confirm_session_methods(webauthn_supported:))
    end
  end

  def list_second_factors
    raise Discourse::NotFound unless second_factor_management_enabled?

    webauthn_supported =
      params.key?(:webauthn_supported) ? params[:webauthn_supported].to_s == "true" : true

    case second_factor_management_access(webauthn_supported:)
    when :allowed
      totp_second_factors =
        current_user
          .totps
          .select(:id, :name, :last_used, :created_at, :method)
          .where(enabled: true)
          .order(:created_at)
          .as_json(only: %i[id name method last_used])

      security_keys =
        current_user
          .security_keys
          .where(factor_type: UserSecurityKey.factor_types[:second_factor])
          .order(:created_at)
          .as_json(only: %i[id user_id credential_id public_key factor_type enabled name last_used])

      render json: success_json.merge(totps: totp_second_factors, security_keys: security_keys)
    when :external_login_required
      render json: success_json.merge(external_login_required: true)
    when :confirmation_required
      render json:
               success_json.merge(
                 unconfirmed_session: true,
                 methods: confirm_session_methods(webauthn_supported:),
               )
    else
      raise Discourse::InvalidAccess
    end
  end

  def create_second_factor_backup
    backup_codes = current_user.generate_backup_codes

    render json: success_json.merge(backup_codes: backup_codes)
  end

  def create_second_factor_totp
    require "rotp" if !defined?(ROTP)
    require "rqrcode" if !defined?(RQRCode)
    totp_data = ROTP::Base32.random
    server_session["staged-totp-#{current_user.id}"] = totp_data
    qrcode_png =
      RQRCode::QRCode.new(current_user.totp_provisioning_uri(totp_data)).as_png(
        border_modules: 1,
        size: 240,
      )

    render json:
             success_json.merge(key: totp_data.scan(/.{4}/).join(" "), qr: qrcode_png.to_data_url)
  end

  def create_second_factor_security_key
    if current_user.all_security_keys.count >= UserSecurityKey::MAX_KEYS_PER_USER
      render_json_error(I18n.t("login.too_many_security_keys"), status: 422)
      return
    end

    challenge_session = DiscourseWebauthn.stage_challenge(current_user, server_session)
    render json:
             success_json.merge(
               challenge: challenge_session.challenge,
               rp_id: DiscourseWebauthn.rp_id,
               rp_name: DiscourseWebauthn.rp_name,
               supported_algorithms: ::DiscourseWebauthn::SUPPORTED_ALGORITHMS,
               user_secure_id: current_user.create_or_fetch_secure_identifier,
               existing_active_credential_ids:
                 current_user.second_factor_security_key_credential_ids,
             )
  end

  def register_second_factor_security_key
    params.require(:name)
    params.require(:attestation)
    params.require(:clientData)

    ::DiscourseWebauthn::RegistrationService.new(
      current_user,
      params,
      session: server_session,
      factor_type: UserSecurityKey.factor_types[:second_factor],
    ).register_security_key
    render json: success_json
  rescue ::DiscourseWebauthn::SecurityKeyError => err
    render json: failed_json.merge(error: err.message)
  end

  def create_passkey
    raise Discourse::NotFound unless SiteSetting.enable_passkeys

    challenge_session = DiscourseWebauthn.stage_challenge(current_user, server_session)
    render json:
             success_json.merge(
               challenge: challenge_session.challenge,
               rp_id: DiscourseWebauthn.rp_id,
               rp_name: DiscourseWebauthn.rp_name,
               supported_algorithms: ::DiscourseWebauthn::SUPPORTED_ALGORITHMS,
               user_secure_id: current_user.create_or_fetch_secure_identifier,
               existing_passkey_credential_ids: current_user.passkey_credential_ids,
             )
  end

  def register_passkey
    raise Discourse::NotFound unless SiteSetting.enable_passkeys

    params.require(:name)
    params.require(:attestation)
    params.require(:clientData)

    key =
      ::DiscourseWebauthn::RegistrationService.new(
        current_user,
        params,
        session: server_session,
        factor_type: UserSecurityKey.factor_types[:first_factor],
      ).register_security_key

    render json: success_json.merge(id: key.id, name: key.name)
  rescue ::DiscourseWebauthn::SecurityKeyError => err
    render_json_error(err.message, status: 401)
  end

  def delete_passkey
    raise Discourse::NotFound unless SiteSetting.enable_passkeys

    security_key =
      current_user.security_keys.find_by(
        id: params[:id].to_i,
        factor_type: UserSecurityKey.factor_types[:first_factor],
      )

    if security_key && current_user.passkey_credential_ids.length == 1
      if !current_user.has_password? && current_user.associated_accounts.blank?
        return render json: { success: false, message: I18n.t("user.cannot_remove_all_auth") }
      end
    end

    security_key&.destroy!

    render json: success_json
  end

  def rename_passkey
    raise Discourse::NotFound unless SiteSetting.enable_passkeys

    params.require(:id)
    params.require(:name)

    passkey =
      current_user.security_keys.find_by(
        id: params[:id].to_i,
        factor_type: UserSecurityKey.factor_types[:first_factor],
      )
    raise Discourse::InvalidParameters.new(:id) unless passkey

    passkey.update!(name: params[:name])
    render json: success_json
  end

  def update_security_key
    user_security_key = current_user.second_factor_security_keys.find_by(id: params[:id].to_i)
    raise Discourse::InvalidParameters unless user_security_key

    user_security_key.update!(name: params[:name]) if params[:name] && params[:name].present?
    user_security_key.update!(enabled: false) if params[:disable] == "true"

    render json: success_json
  end

  def enable_second_factor_totp
    if params[:second_factor_token].blank?
      return render json: failed_json.merge(error: I18n.t("login.missing_second_factor_code"))
    end
    if params[:name].blank?
      return render json: failed_json.merge(error: I18n.t("login.missing_second_factor_name"))
    end
    auth_token = params[:second_factor_token]

    totp_data = server_session["staged-totp-#{current_user.id}"]
    totp_object = current_user.get_totp_object(totp_data)

    rate_limit_second_factor!(current_user)

    authenticated =
      auth_token.present? &&
        totp_object.verify(
          auth_token,
          drift_ahead: SecondFactorManager::TOTP_ALLOWED_DRIFT_SECONDS,
          drift_behind: SecondFactorManager::TOTP_ALLOWED_DRIFT_SECONDS,
        )
    unless authenticated
      return render json: failed_json.merge(error: I18n.t("login.invalid_second_factor_code"))
    end
    current_user.create_totp(data: totp_data, name: params[:name], enabled: true)
    render json: success_json
  end

  def disable_second_factor
    # delete all second factors for a user
    current_user.user_second_factors.destroy_all
    current_user.second_factor_security_keys.destroy_all

    Jobs.enqueue(
      :critical_user_email,
      type: "account_second_factor_disabled",
      user_id: current_user.id,
    )

    render json: success_json
  end

  def update_second_factor
    params.require(:second_factor_target)
    update_second_factor_method = params[:second_factor_target].to_i

    if update_second_factor_method == UserSecondFactor.methods[:totp]
      params.require(:id)
      second_factor_id = params[:id].to_i
      user_second_factor = current_user.user_second_factors.totps.find_by(id: second_factor_id)
    elsif update_second_factor_method == UserSecondFactor.methods[:backup_codes]
      user_second_factor = current_user.user_second_factors.backup_codes
    end

    raise Discourse::InvalidParameters unless user_second_factor

    user_second_factor.update!(name: params[:name]) if params[:name] && params[:name].present?
    if params[:disable] == "true"
      # Disabling backup codes deletes *all* backup codes
      if update_second_factor_method == UserSecondFactor.methods[:backup_codes]
        current_user
          .user_second_factors
          .where(method: UserSecondFactor.methods[:backup_codes])
          .destroy_all
      else
        user_second_factor.update!(enabled: false)
      end
    end

    render json: success_json
  end

  def revoke_account
    user = fetch_user_from_params
    guardian.ensure_can_edit!(user)
    provider_name = params.require(:provider_name)

    # Using Discourse.authenticators rather than Discourse.enabled_authenticators so users can
    # revoke permissions even if the admin has temporarily disabled that type of login
    authenticator = Discourse.authenticators.find { |a| a.name == provider_name }
    raise Discourse::NotFound if authenticator.nil? || !authenticator.can_revoke?

    if user.associated_accounts&.length == 1
      if !user.has_password? && user.passkey_credential_ids.blank?
        return render json: { success: false, message: I18n.t("user.cannot_remove_all_auth") }
      end
    end

    skip_remote = params.permit(:skip_remote)

    # We're likely going to contact the remote auth provider, so hijack request
    hijack do
      DiscourseEvent.trigger(:before_auth_revoke, authenticator, user)
      result = authenticator.revoke(user, skip_remote: skip_remote)
      if result
        render json: success_json
      else
        render json: {
                 success: false,
                 message: I18n.t("associated_accounts.revoke_failed", provider_name: provider_name),
               }
      end
    end
  end

  def revoke_auth_token
    user = fetch_user_from_params
    guardian.ensure_can_edit!(user)

    if params[:token_id]
      UserAuthToken.revoke_device!(
        user,
        params[:token_id],
        current_login_id: guardian.current_login_id,
      )

      MessageBus.publish "/file-change", ["refresh"], user_ids: [user.id]
    else
      user.revoke_family_sessions!
      user.logged_out
    end

    render json: success_json
  end

  def feature_topic
    user = fetch_user_from_params
    topic = Topic.find_by(id: params[:topic_id].to_i)
    raise Discourse::NotFound unless guardian.can_see?(topic)

    if !guardian.can_feature_topic?(user, topic)
      return(
        render_json_error(
          I18n.t("activerecord.errors.models.user_profile.attributes.featured_topic_id.invalid"),
          403,
        )
      )
    end

    user.user_profile.update(featured_topic_id: topic.id)
    render json: success_json
  end

  def clear_featured_topic
    user = fetch_user_from_params
    guardian.ensure_can_edit!(user)
    user.user_profile.update(featured_topic_id: nil)
    render json: success_json
  end

  BOOKMARKS_LIMIT = 20

  def bookmarks
    user = fetch_user_from_params
    guardian.ensure_can_see_bookmarks!(user)
    user_guardian = Guardian.new(user)

    respond_to do |format|
      format.json do
        bookmark_list =
          UserBookmarkList.new(
            user: user,
            guardian: guardian,
            search_term: params[:q],
            page: params[:page],
            per_page: fetch_limit_from_params(default: nil, max: BOOKMARKS_LIMIT),
          )

        bookmark_list.load

        if bookmark_list.bookmarks.empty?
          render json: { bookmarks: [] }
        else
          page = params[:page].to_i + 1
          bookmark_list.more_bookmarks_url =
            "#{Discourse.base_path}/u/#{params[:username]}/bookmarks.json?page=#{page}"
          render_serialized(bookmark_list, UserBookmarkListSerializer)
        end
      end
      format.ics do
        @calendar_name =
          I18n.t("calendar_subscriptions.bookmarks_feed_name", site_title: SiteSetting.title)

        bookmark_query = Bookmark.with_reminders.where(user_id: user.id)

        after_param = params[:after].presence || 3.months.ago.iso8601
        after_date = after_param == "now" ? Time.current : after_param.to_datetime
        bookmark_query = bookmark_query.where("reminder_at >= ?", after_date)

        @bookmark_reminders =
          bookmark_query
            .order(:reminder_at)
            .filter_map do |bookmark|
              next if !bookmark.registered_bookmarkable.can_see?(user_guardian, bookmark)

              bookmark.registered_bookmarkable.serializer.new(
                bookmark,
                scope: user_guardian,
                root: false,
              )
            end
      end
    end
  end

  USER_MENU_LIST_LIMIT = 20
  def user_menu_bookmarks
    if !current_user.username_equals_to?(params[:username])
      raise Discourse::InvalidAccess.new("username doesn't match current_user's username")
    end

    reminder_notifications =
      current_user.notification_feed.menu(
        limit: USER_MENU_LIST_LIMIT,
        types: [Notification.types[:bookmark_reminder]],
        state: :unread,
      )
    if reminder_notifications.size < USER_MENU_LIST_LIMIT
      exclude_bookmark_ids =
        reminder_notifications.filter_map { |notification| notification.data_hash[:bookmark_id] }

      bookmark_list =
        UserBookmarkList.new(
          user: current_user,
          guardian: guardian,
          per_page: USER_MENU_LIST_LIMIT - reminder_notifications.size,
        )

      bookmark_list.load do |query|
        query.where.not(id: exclude_bookmark_ids) if exclude_bookmark_ids.present?
      end
    end

    if reminder_notifications.present?
      Notification.populate_acting_user(reminder_notifications)
      serialized_notifications = serialize_data(reminder_notifications, NotificationSerializer)
    end

    if bookmark_list
      serialized_bookmarks = serialize_data(bookmark_list.bookmarks, UserMenuBookmarkSerializer)
    end

    current_user.publish_notifications_state if !@readonly_mode

    render json: {
             notifications: serialized_notifications || [],
             bookmarks: serialized_bookmarks || [],
           }
  end

  def user_menu_messages
    if !current_user.username_equals_to?(params[:username])
      raise Discourse::InvalidAccess.new("username doesn't match current_user's username")
    end

    if !current_user.staff? &&
         !current_user.in_any_groups?(SiteSetting.personal_message_enabled_groups_map)
      raise Discourse::InvalidAccess.new("personal messages are disabled.")
    end

    unread_notifications =
      current_user.notification_feed.menu(
        limit: USER_MENU_LIST_LIMIT,
        types: [Notification.types[:private_message], Notification.types[:group_message_summary]],
        state: :unread,
      )

    if unread_notifications.size < USER_MENU_LIST_LIMIT
      exclude_topic_ids = unread_notifications.filter_map(&:topic_id).uniq
      limit = USER_MENU_LIST_LIMIT - unread_notifications.size

      messages =
        TopicQuery
          .new(current_user, per_page: limit)
          .private_messages_direct_and_groups(
            current_user,
            groups_messages_notification_level: :watching,
          ) do |query|
            if exclude_topic_ids.present?
              query.where.not(id: exclude_topic_ids)
            else
              query
            end
          end

      read_notifications =
        current_user.notification_feed.menu(
          limit:,
          types: [Notification.types[:group_message_summary]],
          state: :read,
        )
    end

    notifications = unread_notifications + read_notifications.to_a
    Notification.populate_acting_user(notifications) if notifications.present?

    if unread_notifications.present?
      serialized_unread_notifications = serialize_data(unread_notifications, NotificationSerializer)
    end

    serialized_messages = serialize_data(messages, UserMenuMessageSerializer) if messages

    if read_notifications.present?
      serialized_read_notifications = serialize_data(read_notifications, NotificationSerializer)
    end

    current_user.publish_notifications_state if !@readonly_mode

    render json: {
             unread_notifications: serialized_unread_notifications || [],
             read_notifications: serialized_read_notifications || [],
             topics: serialized_messages || [],
           }
  end

  private

  def create_user_from_params(user, new_user_params, signup_email: nil)
    authentication = UserAuthenticator.new(user, server_session)
    authentication.unstage!(signup_email:) if signup_email

    custom_fields = new_user_params[:custom_fields]
    user.attributes = new_user_params.except(:custom_fields)
    user.custom_fields.merge!(custom_fields) if custom_fields.respond_to?(:to_hash)

    # Handle API approval and
    # auto approve users based on auto_approve_email_domains setting
    if user.approved? || EmailValidator.can_auto_approve_user?(user.email)
      ReviewableUser.set_approved_fields!(user, current_user)
    end

    error =
      UserCreator.assign_signup_fields(
        user,
        signup_only: !(current_user&.admin? && is_api?),
      ) { |field| clean_custom_field_values(field) }
    return fail_with(error) if error

    # Handle associated accounts
    associations = []
    if params[:external_ids].is_a?(ActionController::Parameters) && current_user&.admin? && is_api?
      params[:external_ids].each do |provider_name, provider_uid|
        authenticator = Discourse.enabled_authenticators.find { |a| a.name == provider_name }
        raise Discourse::InvalidParameters.new(:external_ids) if !authenticator&.is_managed?

        association =
          UserAssociatedAccount.find_or_initialize_by(
            provider_name: provider_name,
            provider_uid: provider_uid,
          )
        associations << association
      end
    end

    if !authentication.has_authenticator? && !SiteSetting.enable_local_logins &&
         !(current_user&.admin? && is_api?)
      return render body: nil, status: :forbidden
    end

    authentication.start

    if authentication.email_valid? && !authentication.authenticated?
      # posted email is different that the already validated one?
      return fail_with("login.incorrect_username_email_or_password")
    end

    activation = UserActivator.new(user, request, server_session, cookies)
    activation.start

    if user.save
      active_after_save = user.active?
      user.with_lock do
        if (!active_after_save && user.active?) || !authentication.finish
          fail_with("login.something_already_taken")
        else
          finish_registration(user, authentication, activation, associations)
        end
      end
    elsif SiteSetting.hide_email_address_taken && user.errors.size == 1 &&
          user.errors[:primary_email]&.include?(I18n.t("errors.messages.taken"))
      message = activation.success_message
      server_session["user_created_message"] = message
      session.delete(SessionController::ACTIVATE_USER_KEY)
      server_session.delete(:authentication)

      existing_user = User.find_by_email(user.primary_email&.email)
      if !existing_user && SiteSetting.normalize_emails
        existing_user = UserEmail.find_by_normalized(user.primary_email&.email)&.user
      end
      if existing_user
        Jobs.enqueue(:critical_user_email, type: "account_exists", user_id: existing_user.id)
      end

      render json: { success: true, active: false, message: message }
    else
      taken_message = I18n.t("errors.messages.taken")
      if SiteSetting.hide_email_address_taken && user.errors[:primary_email].include?(taken_message)
        user.errors.delete(:primary_email)
      end

      email_alias_taken =
        SiteSetting.normalize_emails? && user.errors[:primary_email]&.include?(taken_message) &&
          User.find_by_email(user.primary_email&.email).nil? &&
          UserEmail.find_by_normalized(user.primary_email&.email).present?

      errors = user.errors.to_hash
      errors[:email] = errors.delete(:primary_email) if errors[:primary_email]

      full_messages =
        if email_alias_taken
          alias_message = I18n.t("user.email.alias_taken")
          errors[:email] = errors[:email].map { |msg| msg == taken_message ? alias_message : msg }
          user.errors.map do |err|
            if err.attribute == :primary_email && err.message == taken_message
              user.errors.full_message(:email, alias_message)
            else
              err.full_message
            end
          end
        else
          user.errors.full_messages
        end

      render json: {
               success: false,
               message: I18n.t("login.errors", errors: full_messages.join("\n")),
               errors: errors,
               values: {
                 name: user.name,
                 username: user.username,
                 email: user.primary_email&.email,
               },
               is_developer: UsernameCheckerService.is_developer?(user.email),
             }
    end
  end

  def finish_registration(user, authentication, activation, associations)
    activation.finish
    if expires_at = authentication.enrollment_proof_expires_at
      Auth::SessionConfirmation.mark_fresh_login!(request, user, expires_at:)
    elsif Auth::SessionConfirmation.browser_token(request, user)
      Auth::SessionConfirmation.mark_fresh_login!(request, user)
    end
    associations.each { |a| a.update!(user: user) }
    user.update_timezone_if_missing(params[:timezone])

    server_session.delete(HONEYPOT_KEY)
    server_session.delete(CHALLENGE_KEY)

    # save user email in session, to show on account-created page
    server_session["user_created_message"] = activation.message
    session[SessionController::ACTIVATE_USER_KEY] = user.id

    # If the user was created as active this will
    # ensure their email is confirmed and
    # add them to the review queue if they need to be approved
    user.activate if user.active?

    render json: { success: true, active: user.active?, message: activation.message }.merge(
             SiteSetting.hide_email_address_taken ? {} : { user_id: user.id },
           )
  end

  def ensure_random_username_access
    raise Discourse::NotFound if !SiteSetting.enable_random_usernames
    return redirect_to_login_if_required if current_user
    return if !SiteSetting.login_required?
    return if server_session[SessionController::LOGIN_CODE_USERNAME_STEP_KEY] == true

    signup_token = request.headers["X-Discourse-Signup-Token"].to_s
    signup_proof =
      if signup_token.match?(/\A[0-9a-f]{64}\z/)
        server_session["#{SessionController::LOGIN_CODE_SIGNUP_KEY_PREFIX}#{signup_token}"]
      end
    raise Discourse::InvalidAccess if !signup_proof.is_a?(Hash)
  end

  def assign_topic_post_count(user_serializer)
    topic_id = params[:include_post_count_for].to_i
    if topic_id != 0 && guardian.can_see?(Topic.find_by_id(topic_id))
      user_serializer.topic_post_count = {
        topic_id => Post.secured(guardian).where(topic_id: topic_id, user_id: @user.id).count,
      }
    end
  end

  def clean_custom_field_values(field)
    UserCreator.clean_custom_field_values(field, params.dig(:user_fields, field.id.to_s))
  end

  def ensure_external_ids_allowed!
    raise Discourse::InvalidAccess if !full_access_api_key?
  end

  def full_access_api_key?
    return false if !is_api?

    key_value =
      request.env[Auth::DefaultCurrentUserProvider::HEADER_API_KEY] ||
        request[Auth::DefaultCurrentUserProvider::API_KEY]

    ApiKey.active.with_key(key_value).first&.api_key_scopes&.blank? == true
  end

  def confirm_signup_token(token)
    scope = EmailToken.scopes[:signup]
    user_id = EmailToken.confirmable(token, scope:)&.user_id
    keep_password = user_id.present? && session[SessionController::ACTIVATE_USER_KEY] == user_id
    EmailToken.confirm(token, scope:, keep_password:)
  end

  def password_reset_find_user(token, committing_change:)
    @user =
      if committing_change
        EmailToken.confirm(token, scope: EmailToken.scopes[:password_reset])
      else
        EmailToken.confirmable(token, scope: EmailToken.scopes[:password_reset])&.user
      end

    if @user
      server_session["password-#{token}"] = @user.id
    elsif user_id = server_session["password-#{token}"].to_i
      confirmed_token =
        EmailToken
          .active
          .where(
            token_hash: EmailToken.hash_token(token),
            scope: [nil, EmailToken.scopes[:password_reset]],
            confirmed: true,
          )
          .find_by(user_id: user_id)
      @user = confirmed_token&.user
    end

    @error = I18n.t("password_reset.no_token", base_url: Discourse.base_url) if !@user
  end

  def respond_to_suspicious_request
    if suspicious?(params)
      render json: {
               success: true,
               active: false,
               message: I18n.t("login.activate_email", email: params[:email]),
             }
    end
  end

  def suspicious?(params)
    return false if current_user && is_api? && current_user.admin?
    honeypot_or_challenge_fails?(params) || SiteSetting.invite_only?
  end

  def honeypot_or_challenge_fails?(params)
    return false if is_api?
    params[:password_confirmation] != honeypot_value ||
      params[:challenge] != challenge_value.try(:reverse)
  end

  def user_params
    permitted = %i[
      name
      email
      password
      username
      title
      date_of_birth
      muted_usernames
      allowed_pm_usernames
      theme_ids
      locale
      bio_raw
      location
      website
      dismissed_banner_key
      profile_background_upload_url
      card_background_upload_url
      primary_group_id
      flair_group_id
      featured_topic_id
    ]

    editable_custom_fields = User.editable_user_custom_fields(by_staff: current_user.try(:staff?))
    permitted << { custom_fields: editable_custom_fields } if editable_custom_fields.present?
    permitted.concat(
      UserUpdater.editable_options - %i[understood_languages hidden_composer_toolbar_buttons],
    )
    permitted << UserUpdater::LEGACY_SHOW_ORIGINAL_CONTENT_ATTR
    permitted << { understood_languages: [] }
    permitted << { hidden_composer_toolbar_buttons: [] }
    permitted.concat UserUpdater::CATEGORY_IDS.keys.map { |k| { k => [] } }
    permitted.concat UserUpdater::TAG_NAMES.keys
    permitted << UserUpdater::NOTIFICATION_SCHEDULE_ATTRS

    if params.has_key?(:sidebar_category_ids) && params[:sidebar_category_ids].blank?
      params[:sidebar_category_ids] = []
    end

    permitted << { sidebar_category_ids: [] }

    if SiteSetting.tagging_enabled
      if params.has_key?(:sidebar_tag_names) && params[:sidebar_tag_names].blank?
        params[:sidebar_tag_names] = []
      end

      permitted << { sidebar_tag_names: [] }
    end

    if SiteSetting.enable_user_status
      permitted << :status
      permitted << { status: %i[emoji description ends_at] }
    end

    result =
      params.permit(permitted, theme_ids: [], seen_popups: []).reverse_merge(
        ip_address: request.remote_ip,
        registration_ip_address: request.remote_ip,
      )

    if !UsernameCheckerService.is_developer?(result["email"]) && is_api? && current_user.present? &&
         current_user.admin?
      result.merge!(params.permit(:active, :staged, :approved))
    end

    DiscoursePluginRegistry.apply_modifier(
      :users_controller_update_user_params,
      result,
      current_user,
      params,
    )
  end

  def fail_with(key)
    render json: { success: false, message: I18n.t(key) }
  end

  def track_visit_to_user_profile
    user_profile_id = @user.user_profile.id
    ip = request.remote_ip
    user_id = (current_user.id if current_user)

    Scheduler::Defer.later "Track profile view visit" do
      UserProfileView.add(user_profile_id, ip, user_id)
    end
  end

  def clashing_with_existing_route?(username)
    UsernameValidator.clashing_with_existing_route?(username)
  end

  def confirm_server_session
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

    if !params[:password].present? && !params[:publicKeyCredential].present? &&
         !params[:login_code].present?
      raise Discourse::InvalidParameters.new "Missing password, passkey, or email code"
    end

    if params[:login_code].present?
      raise Discourse::NotFound unless email_code_confirmation_allowed?
    end

    if params[:publicKeyCredential].present?
      raise Discourse::NotFound unless SiteSetting.enable_passkeys
    end

    if params[:password].present?
      return false if !current_user.confirm_password?(params[:password])
    end

    if params[:publicKeyCredential].present?
      passkey =
        ::DiscourseWebauthn::AuthenticationService.new(
          current_user,
          params[:publicKeyCredential],
          session: server_session,
          factor_type: UserSecurityKey.factor_types[:first_factor],
        ).authenticate_security_key

      return false if !passkey
    end

    if params[:login_code].present?
      unless Auth::SessionConfirmation.verify_email_code!(
               request,
               current_user,
               params[:login_code],
               mark_confirmed: false,
             )
        @confirm_session_error = I18n.t("email_login_code.invalid_code")
        return false
      end

      if !params[:password].present? && !params[:publicKeyCredential].present? &&
           current_user.requires_second_factor_for_login?
        token = Auth::SessionConfirmation.browser_token(request, current_user)
        return false if !token

        start_login_second_factor!(
          flow: CONFIRM_SESSION_EMAIL_CODE_SECOND_FACTOR_FLOW,
          target_user: current_user,
          callback_path: confirm_session_second_factor_path,
          description: I18n.t("second_factor_auth.actions.confirm_session.description"),
        ) { { origin: confirm_session_origin, token_id: token.id, email: current_user.email } }
        return false
      end
    end

    Auth::SessionConfirmation.mark_confirmed!(request, current_user, local: true)
  end

  def server_session_confirmed?
    Auth::SessionConfirmation.confirmed?(
      request,
      current_user,
      local_logins_available:
        SiteSetting.enable_local_logins && !SiteSetting.enable_discourse_connect,
    )
  end

  def session_is_trusted?
    if !current_user || current_user.anonymous? || current_user.is_impersonating || is_api? ||
         is_user_api? || SiteSetting.enable_discourse_connect
      return false
    end

    server_session_confirmed? || Auth::SessionConfirmation.fresh_login?(request, current_user)
  end

  def email_code_confirmation_allowed?
    !SiteSetting.enable_discourse_connect && SiteSetting.enable_local_logins &&
      SiteSetting.enable_local_logins_via_email && current_user&.active? &&
      current_user.email_confirmed?
  end

  def confirm_session_methods(webauthn_supported: true)
    if !current_user || current_user.anonymous? || current_user.is_impersonating || is_api? ||
         is_user_api? || SiteSetting.enable_discourse_connect
      return { password: false, passkey: false, email_code: false, external_providers: [] }
    end

    local_logins_available = SiteSetting.enable_local_logins
    {
      password: local_logins_available && current_user.has_password?,
      passkey:
        local_logins_available && webauthn_supported && SiteSetting.enable_passkeys &&
          current_user.passkey_credential_ids.any?,
      email_code: email_code_confirmation_allowed?,
      external_providers: Auth::SessionConfirmation.connected_external_providers(current_user),
    }
  end

  def any_confirm_session_method?(methods)
    methods[:password] || methods[:passkey] || methods[:email_code] ||
      methods[:external_providers].present?
  end

  def second_factor_management_access(webauthn_supported: true)
    if !current_user || current_user.anonymous? || current_user.is_impersonating || is_api? ||
         is_user_api? || SiteSetting.enable_discourse_connect
      return :denied
    end

    return :allowed if session_is_trusted?

    if any_confirm_session_method?(confirm_session_methods(webauthn_supported:))
      :confirmation_required
    else
      :external_login_required
    end
  end

  def check_second_factor_management_session
    raise Discourse::NotFound unless second_factor_management_enabled?

    case second_factor_management_access
    when :allowed
      nil
    when :external_login_required
      render_json_error(
        I18n.t("login.second_factor_external_login_required"),
        status: :forbidden,
        skip_error_prefix: true,
        type: "second_factor_external_login_required",
      )
    else
      raise Discourse::InvalidAccess
    end
  end

  def second_factor_management_enabled?
    !SiteSetting.enable_discourse_connect &&
      (SiteSetting.enable_local_logins || SiteSetting.enforce_second_factor_on_external_auth)
  end

  def summary_cache_key(user)
    [
      "user_summary",
      user.id,
      current_user&.id.to_i,
      I18n.locale,
      ContentLocalization.automatically_translate?(guardian),
    ].join(":")
  end

  def render_invite_error(message)
    render json: { invites: [], can_see_invite_details: false, error: message }
  end

  def serialize_found_users(users)
    serializer =
      ActiveModel::ArraySerializer.new(
        users,
        each_serializer: FoundUserSerializer,
        include_status: true,
      )
    { users: serializer.as_json }
  end

  def confirm_session_origin
    raw_origin = params[:origin].to_s.strip
    if raw_origin.present?
      parsed =
        begin
          URI.parse(raw_origin)
        rescue URI::Error
        end

      if valid_confirm_session_origin?(parsed)
        origin = +"#{parsed.path}"
        origin << "?#{parsed.query}" if parsed.query
        return origin
      end
    end

    Discourse.base_path("/")
  end

  def valid_confirm_session_origin?(uri)
    return false if uri.nil?
    return false if uri.scheme.present? || uri.host.present?
    if !uri.path&.start_with?("/") || uri.path.start_with?("//") || uri.path.include?("\\")
      return false
    end
    if Discourse.base_path.present? && uri.path != Discourse.base_path &&
         !uri.path.start_with?("#{Discourse.base_path}/")
      return false
    end
    return false if uri.path.start_with?("#{Discourse.base_path}/auth/")
    return false if uri.path.start_with?("#{Discourse.base_path}/login")
    return false if uri.path.start_with?("#{Discourse.base_path}/session/2fa")
    true
  end
end
