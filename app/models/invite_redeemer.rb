# frozen_string_literal: true

# NOTE: There are a _lot_ of complicated rules and conditions for our
# invite system, and the code is spread out through a lot of places.
# Tread lightly and read carefully when modifying this code. You may
# also want to look at:
#
# * InvitesController
# * SessionController
# * Invite model
# * User model
#
# Invites that are scoped to a specific email (email IS NOT NULL on the Invite
# model) have different rules to invites that are considered an "invite link",
# (email IS NULL) on the Invite model.
class InviteRedeemer
  class CurrentRedemption < ActiveSupport::CurrentAttributes
    attribute :email
  end
  private_constant :CurrentRedemption

  def self.redemption_in_progress_for?(email)
    CurrentRedemption.email == email.to_s.strip.downcase
  end

  attr_reader :invite,
              :email,
              :username,
              :name,
              :password,
              :user_custom_fields,
              :ip_address,
              :session,
              :email_token,
              :email_verified,
              :redeeming_user

  def initialize(
    invite:,
    email: nil,
    username: nil,
    name: nil,
    password: nil,
    user_custom_fields: nil,
    ip_address: nil,
    session: nil,
    email_token: nil,
    email_verified: false,
    redeeming_user: nil
  )
    @invite = invite
    @username = username
    @name = name
    @password = password
    @user_custom_fields = user_custom_fields
    @ip_address = ip_address
    @session = session
    @email_token = email_token
    @email_verified = email_verified
    @redeeming_user = redeeming_user

    ensure_email_is_present!(email)
  end

  def redeem(delete_duplicates: true)
    @delete_duplicates = delete_duplicates
    CurrentRedemption.set(email: email.strip.downcase) do
      Invite.transaction do
        if can_redeem_invite? && mark_invite_redeemed
          process_invitation
          invited_user
        end
      end
    end
  end

  def consume_private_topic_grant(topic_invite_id)
    invite.with_lock("FOR UPDATE NOWAIT") do
      return if !invite.is_email_invite? || !invite.email_matches?(email) || !invite.redeemable?
      return if !email_ownership_verified?

      consume_private_topic_grants(invite.topic_invites.where(id: topic_invite_id), notify: false)
    end
  end

  def complete_private_topic_grants
    return if !redeeming_user&.active?

    invite.with_lock do
      return if !invite.is_email_invite? || !invite.email_matches?(redeeming_user.email)
      return if invite.expired? || invite.deleted_at?
      return if !email_ownership_verified?

      if !invite.redeemed?
        deferred_topics = invite.topic_invites.where(deferred_recipient_id: redeeming_user.id)
        consume_private_topic_grants(deferred_topics, notify: true)
        return
      end

      record = InvitedUser.find_by(invite_id: invite.id, user_id: redeeming_user.id)
      return if record.blank?

      record.with_lock do
        return if !record.private_topic_grants_pending

        # Keep completion and its marker atomic so retries cannot recreate removed grants.
        add_to_private_topics_if_invited(invite.topic_invites, notify: true)
        record.update!(private_topic_grants_pending: false)
      end
    end
  end

  def complete_admin_grant(record)
    invite.with_lock do
      return if invite.expired? || invite.deleted_at? || !invite.link_valid?
      return if !invite.admin_invite_improvements_enabled?

      record.reload
      return if record.admin_grant_pending_email != email || !email_ownership_verified?

      grant_preconfirmed_admin
      record.update!(admin_grant_pending_email: nil)
    end
  end

  # The email must be present in some form since many of the methods
  # for processing + redemption rely on it. If it's still nil after
  # these checks then we have hit an edge case and should not proceed!
  def ensure_email_is_present!(email)
    if email.blank?
      Rails.logger.warn(
        "email param was blank in InviteRedeemer for invite ID #{@invite.id}. The `redeeming_user` was #{@redeeming_user.present? ? "(ID: #{@redeeming_user.id})" : "not"} present.",
      )
    end

    if email.blank? && @invite.is_email_invite?
      @email = @invite.email
    elsif @redeeming_user.present? && !email_verified
      @email = @redeeming_user.email
    else
      @email = email
    end

    raise Discourse::InvalidParameters if @email.blank?
  end

  # This will _never_ be called if there is a redeeming_user being passed
  # in to InviteRedeemer -- see invited_user below.
  def self.create_user_from_invite(
    email:,
    invite:,
    username: nil,
    name: nil,
    password: nil,
    user_custom_fields: nil,
    ip_address: nil,
    session: nil,
    email_token: nil,
    email_verified: false
  )
    raise Discourse::SiteArchived if SiteSetting.site_archived

    email_token =
      (invite.email_token if email == invite.email && invite.email_token_matches?(email_token))

    if email_verified && username.present?
      available_username = username
    elsif username && UsernameValidator.new(username).valid_format? &&
          User.username_available?(username, email)
      available_username = username
    elsif email_verified
      available_username =
        UserNameSuggester.suggest(email, allow_generic_fallback: false) ||
          RandomUsernameGenerator.generate || UserNameSuggester.suggest(email)
    else
      available_username = UserNameSuggester.suggest(email)
    end

    verified_by_invite_token =
      invite.emailed_status != Invite.emailed_status_types[:not_required] &&
        email == invite.email && invite.email_token.present? && email_token == invite.email_token

    signup_email = email.strip.downcase
    User.transaction do
      user = User.where(staged: true).with_email(signup_email).first
      if user
        user.lock!
        if !user.staged? || !user.user_emails.where(email: signup_email).exists?
          raise ActiveRecord::RecordNotSaved.new(I18n.t("login.something_already_taken"))
        end
        authenticator = UserAuthenticator.new(user, session, require_password: false)
        authenticator.unstage!(signup_email:)
        if email_verified || verified_by_invite_token || authenticator.authenticated?(email: email)
          user.user_password&.destroy!
          user.association(:user_password).reset
          user
            .user_associated_accounts
            .where.not(id: authenticator.authenticated_associated_account_id(email: email))
            .destroy_all
        end
      end
      user ||= User.new
      authenticator ||= UserAuthenticator.new(user, session, require_password: false)

      user.attributes = {
        email: email,
        username: available_username,
        name: name.presence || (email_verified ? user.name : available_username),
        active: false,
        trust_level: SiteSetting.default_invitee_trust_level,
        ip_address: ip_address,
        registration_ip_address: ip_address,
      }

      if (!SiteSetting.must_approve_users && SiteSetting.invite_only) ||
           (SiteSetting.must_approve_users? && EmailValidator.can_auto_approve_user?(user.email))
        ReviewableUser.set_approved_fields!(user, Discourse.system_user)
      end

      user_fields = UserField.where(show_on_signup: true).includes(:user_field_options)
      if user_custom_fields.present? && user_fields.present?
        field_params = user_custom_fields || {}
        fields = user.custom_fields

        user_fields.each do |f|
          field_params[f.id.to_s] = nil if field_params[f.id.to_s] === "false"
          field_val = UserCreator.clean_custom_field_values(f, field_params[f.id.to_s])
          fields["#{User::USER_FIELD_PREFIX}#{f.id}"] = field_val[
            0...UserField.max_length
          ] if field_val.present?
        end
        user.custom_fields = fields
      end

      if !invite.admin_invite_improvements_enabled? &&
           ((invite.moderator? && invite.invited_by.staff?) || admin_invite_grantable?(invite))
        user.moderator = true
      end

      if password
        user.password = password
        user.password_required!
      end

      if !authenticator.has_authenticator? && !SiteSetting.enable_local_logins
        raise ActiveRecord::RecordNotSaved.new(I18n.t("login.incorrect_username_email_or_password"))
      end

      authenticator.start

      if authenticator.email_valid? && !authenticator.authenticated?
        raise ActiveRecord::RecordNotSaved.new(I18n.t("login.incorrect_username_email_or_password"))
      end

      user.save!
      if !authenticator.finish
        raise ActiveRecord::RecordNotSaved.new(I18n.t("login.something_already_taken"))
      end

      user.activate(keep_password: true) if email_verified || verified_by_invite_token

      User.find(user.id)
    end
  end

  def self.admin_invite_grantable?(invite)
    invite.admin? && invite.invited_by&.admin? &&
      UpcomingChanges.enabled_for_user?(:enable_invite_modal_with_roles, invite.invited_by)
  end

  private

  def can_redeem_invite?
    return false if !invite.redeemable?
    return false if email.blank?

    # Invite scoped to email has already been redeemed by anyone.
    return false if invite.is_email_invite? && InvitedUser.exists?(invite_id: invite.id)

    # The email will be present for either an invite link (where the user provides
    # us the email manually) or for an invite scoped to an email, where we
    # prefill the email and do not let the user modify it.
    #
    # Note that an invite link can also have a domain scope which must be checked.
    email_to_check = email_verified ? email : (redeeming_user&.email || email)

    if invite.email.present? && !invite.email_matches?(email_to_check)
      raise ActiveRecord::RecordNotSaved.new(I18n.t("invite.not_matching_email"))
    end

    if invite.domain.present? && !invite.domain_matches?(email_to_check)
      raise ActiveRecord::RecordNotSaved.new(I18n.t("invite.domain_not_allowed"))
    end

    # Anon user is trying to redeem an invitation, if an existing user already
    # redeemed it then we cannot redeem now.
    redeeming_user ||= User.where(admin: false, staged: false).find_by_email(email)
    if redeeming_user.present? &&
         InvitedUser.exists?(user_id: redeeming_user.id, invite_id: invite.id)
      raise Invite::UserExists.new(I18n.t("invite.existing_user_already_redemeed"))
    end

    true
  end

  # Note that the invited_user is returned by #redeemed, so other places
  # (e.g. the InvitesController) can perform further actions on it, this
  # is why things like send_welcome_message are set without being saved
  # on the model.
  def invited_user
    return @invited_user if defined?(@invited_user)

    # The redeeming user is an already logged in user or a user who is
    # activating their account who is redeeming the invite,
    # which is valid for existing users to be invited to topics or groups.
    if redeeming_user.present?
      @invited_user = redeeming_user
      return @invited_user
    end

    # If there was no logged in user then we must attempt to create
    # one based on the provided params.
    invited_user ||=
      InviteRedeemer.create_user_from_invite(
        email: email,
        invite: invite,
        username: username,
        name: name,
        password: password,
        user_custom_fields: user_custom_fields,
        ip_address: ip_address,
        session: session,
        email_token: email_token,
        email_verified: email_verified,
      )
    invited_user.send_welcome_message = false
    @invited_user = invited_user
    @invited_user
  end

  def process_invitation
    add_to_private_topics_if_invited
    delete_duplicate_invites
    add_user_to_groups
    send_welcome_message
    notify_invitee
    grant_moderator_from_invite
    process_admin_grant
  end

  # Moderator invites grant moderator on redemption. Users created from the
  # invite already have the flag set in create_user_from_invite; this covers
  # existing users redeeming the invite.
  def grant_moderator_from_invite
    return if !invite.moderator? || !invite.invited_by&.staff?
    # An invite can request both roles. Process that combination with the admin grant.
    return if InviteRedeemer.admin_invite_grantable?(invite)

    invited_user.grant_moderation! if !invited_user.moderator?
    StaffActionLogger.new(invite.invited_by).log_grant_moderation(invited_user)
  end

  def process_admin_grant
    return if !InviteRedeemer.admin_invite_grantable?(invite)

    if invite.admin_invite_improvements_enabled?
      if email_ownership_verified?
        grant_preconfirmed_admin
      else
        @invited_user_record.update!(admin_grant_pending_email: Email.downcase(email.strip))
      end
      return
    end

    invited_user.grant_moderation! if !invited_user.moderator?
    StaffActionLogger.new(invite.invited_by).log_grant_moderation(invited_user)

    if invite.invited_by.guardian.can_grant_admin?(invited_user)
      AdminConfirmation.new(invited_user, invite.invited_by).create_confirmation
    end
  end

  def grant_preconfirmed_admin
    return if !invite.admin_confirmed_at

    inviter = User.find_by(id: invite.invited_by_id)
    return if !inviter&.guardian&.can_grant_admin?(invited_user)

    logger = StaffActionLogger.new(inviter)
    invited_user.grant_admin!
    logger.log_grant_admin(invited_user)
    if invite.moderator? && !invited_user.moderator?
      invited_user.grant_moderation!
      logger.log_grant_moderation(invited_user)
    end
  end

  def mark_invite_redeemed
    invite.with_lock("FOR UPDATE NOWAIT") do
      return false if !can_redeem_invite?

      @invited_user_record = InvitedUser.create!(invite_id: invite.id, redeemed_at: Time.zone.now)
      Invite.increment_counter(:redemption_count, invite.id)
      invite.save!
    end

    @invited_user_record.present?
  end

  def add_to_private_topics_if_invited(topic_invites = TopicInvite.all, notify: false)
    # Should not happen because of ensure_email_is_present!, but better to cover bases.
    return if email.blank?

    # User-supplied signup addresses must not grant access before confirmation.
    unless email_ownership_verified?
      record_deferred_private_topic_grants
      return
    end

    topic_invites
      .includes(:topic, invite: :invited_by)
      .joins(:invite)
      .joins(:topic)
      .where("topics.archetype = ?", Archetype.private_message)
      .where("invites.email = ?", Email.downcase(email))
      .find_each do |topic_invite|
        if topic_invite.invite_id != invite.id
          next if !email_verified && !invited_user.active?
          next if !topic_invite.invite.redeemable?
        end

        topic = topic_invite.topic
        inviter = topic_invite.invite.invited_by
        next if inviter.blank? || !inviter.guardian.can_invite_to?(topic)

        if topic_invite.invite_id != invite.id
          InviteRedeemer.new(
            invite: topic_invite.invite,
            email:,
            redeeming_user: invited_user,
            email_verified: true,
          ).consume_private_topic_grant(topic_invite.id)
          next
        end

        if !TopicAllowedUser.exists?(user_id: invited_user.id, topic_id: topic.id)
          TopicAllowedUser.create!(user_id: invited_user.id, topic_id: topic.id)
          notify_private_topic_invitee(topic, inviter) if notify
        end
      end
  end

  def consume_private_topic_grants(topic_invites, notify:)
    return if !topic_invites.exists?

    add_to_private_topics_if_invited(topic_invites, notify:)
    topic_invites.delete_all

    # Any remaining permissions must be accepted through the source invite itself.
    if invite.admin? || invite.moderator? || invite.groups.exists? || invite.topic_invites.exists?
      return
    end

    invite.invited_users.create!(user: invited_user, redeemed_at: Time.zone.now)
    invite.increment!(:redemption_count)
  end

  def notify_private_topic_invitee(topic, inviter)
    return if !invited_user.guardian.can_see?(topic)

    topic.create_invite_notification!(invited_user, Notification.types[:invited_to_topic], inviter)
  rescue Topic::NotAllowed
    # A muted or ignored inviter should not prevent the recipient from confirming their email.
    nil
  end

  def record_deferred_private_topic_grants
    record_other_private_topic_grants
    return if invite.is_invite_link? || !private_topic_invites.where(invite_id: invite.id).exists?

    record =
      @invited_user_record || InvitedUser.find_by(invite_id: invite.id, user_id: invited_user.id)
    record&.update!(private_topic_grants_pending: true)
  end

  def record_other_private_topic_grants
    Invite
      .where(id: private_topic_invites.select(:invite_id))
      .where.not(id: invite.id)
      .find_each do |pm_invite|
        pm_invite.with_lock("FOR UPDATE NOWAIT") do
          next unless pm_invite.redeemable?

          private_topic_invites.where(
            invite_id: pm_invite.id,
            deferred_recipient_id: nil,
          ).update_all(deferred_recipient_id: invited_user.id)
        end
      end
  end

  def private_topic_invites
    TopicInvite
      .joins(:topic, :invite)
      .where("topics.archetype = ?", Archetype.private_message)
      .where("invites.email = ?", Email.downcase(email))
  end

  def email_ownership_verified?
    return true if email_verified || invite.email_token_matches?(email_token)
    return false if !invited_user.active? || !invited_user.email.casecmp?(email)
    return true if invited_user.single_sign_on_record.nil?

    # Provider activation can leave a different, unverified local address in place.
    invited_user.email_tokens.where(email: email, confirmed: true).exists?
  end

  def add_user_to_groups
    guardian = Guardian.new(invite.invited_by)
    new_group_ids = invite.groups.pluck(:id) - invited_user.group_users.pluck(:group_id)
    new_group_ids.each do |id|
      group = Group.find_by(id: id)
      if guardian.can_edit_group?(group)
        invited_user.group_users.create!(group_id: group.id)
        GroupActionLogger.new(invite.invited_by, group).log_add_user_to_group(invited_user)
        DiscourseEvent.trigger(:user_added_to_group, invited_user, group, automatic: false)
      end
    end
  end

  def send_welcome_message
    @invited_user_record.update!(user_id: invited_user.id)
    invited_user.send_welcome_message = true
  end

  def notify_invitee
    return if invite.invited_by.blank?
    invite.invited_by.notifications.create!(
      notification_type: Notification.types[:invitee_accepted],
      data: { display_username: invited_user.username }.to_json,
    )
  end

  def delete_duplicate_invites
    return if !@delete_duplicates || (invite.is_email_invite? && !email_ownership_verified?)

    # Should not happen because of ensure_email_is_present!, but better to cover bases.
    return if email.blank? || invite.is_invite_link?
    return if !email_verified && !invited_user.active?

    Invite
      .where("invites.max_redemptions_allowed = 1")
      .joins("LEFT JOIN invited_users ON invites.id = invited_users.invite_id")
      .where("invited_users.id IS NULL")
      .where("invites.email = ? AND invites.id != ?", email, invite.id)
      .delete_all
  end
end
