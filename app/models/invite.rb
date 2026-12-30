# frozen_string_literal: true

class Invite < ActiveRecord::Base
  class UserExists < StandardError
  end

  class RedemptionFailed < StandardError
  end

  class ValidationFailed < StandardError
  end

  include RateLimiter::OnCreateRecord
  include Trashable

  BULK_INVITE_EMAIL_LIMIT = 200
  DOMAIN_REGEX =
    /\A(([a-zA-Z0-9]|[a-zA-Z0-9][a-zA-Z0-9\-]*[a-zA-Z0-9])\.)+([A-Za-z0-9]|[A-Za-z0-9][A-Za-z0-9\-]*[A-Za-z0-9])\z/
  DESCRIPTION_MAX_LENGTH = 100

  rate_limit :limit_invites_per_day

  belongs_to :invited_by, class_name: "User"

  has_many :invited_users
  has_many :users, through: :invited_users
  has_many :invited_groups
  has_many :groups, through: :invited_groups
  has_many :topic_invites
  has_many :topics, through: :topic_invites, source: :topic

  validates :invited_by_id, presence: true
  validates :email, email: true, allow_blank: true
  validates :custom_message, length: { maximum: 1000 }
  validates :domain, length: { maximum: 500 }
  validates :description, length: { maximum: DESCRIPTION_MAX_LENGTH }
  validate :ensure_max_redemptions_allowed
  validate :valid_redemption_count
  validate :valid_domain, if: :will_save_change_to_domain?
  validate :user_doesnt_already_exist, if: :will_save_change_to_email?
  validate :email_xor_domain
  validate :ensure_valid_admin_invite, if: :admin?
  validate :ensure_valid_moderator_invite, if: :moderator?

  before_create do
    self.invite_key ||= SecureRandom.base58(10)
    self.expires_at ||= SiteSetting.invite_expiry_days.days.from_now
  end

  before_save do
    self.email_token = email.present? ? SecureRandom.hex : nil if will_save_change_to_email?
  end

  before_validation { self.email = Email.downcase(email) unless email.nil? }

  after_update(if: :saved_change_to_email?) do
    # Clear grants for the old address while the update holds the invite lock.
    topic_invites.where.not(deferred_recipient_id: nil).update_all(deferred_recipient_id: nil)
  end

  attribute :email_already_exists

  def self.email_code_enabled?(user = nil)
    UpcomingChanges.enabled_for_user?(:enable_local_logins_via_code, user) &&
      SiteSetting.enable_local_logins && SiteSetting.enable_local_logins_via_email &&
      !SiteSetting.enable_discourse_connect
  end

  def self.emailed_status_types
    @emailed_status_types ||=
      Enum.new(not_required: 0, pending: 1, bulk_pending: 2, sending: 3, sent: 4)
  end

  def user_doesnt_already_exist
    self.email_already_exists = false
    return if email.blank?
    user = Invite.find_user_by_email(email)

    if user
      self.email_already_exists = true
      errors.add(:base, user_exists_error_msg(email))
    end
  end

  def email_xor_domain
    errors.add(:base, I18n.t("invite.email_xor_domain")) if email.present? && domain.present?
  end

  # Even if a domain is specified on the invite, it still counts as
  # an invite link.
  def is_invite_link?
    email.blank?
  end

  # Email invites have specific behaviour and it's easier to visually
  # parse is_email_invite? than !is_invite_link?
  def is_email_invite?
    email.present?
  end

  def redeemable?
    !redeemed? && !expired? && !deleted_at? && !destroyed? && link_valid? &&
      !admin_invite_needs_reissue?
  end

  def admin_invite_needs_reissue?
    admin_confirmed_at.nil? && admin_invite_improvements_enabled?
  end

  def admin_invite_improvements_enabled?
    admin? && invited_by&.upcoming_change_enabled?(:admin_confirm_admin_invite_improvements)
  end

  def redeemed_by_user?(redeeming_user)
    invited_users.exists?(user: redeeming_user)
  end

  def redeemed?
    if is_invite_link?
      redemption_count >= max_redemptions_allowed
    else
      invited_users.count > 0
    end
  end

  def email_matches?(email)
    email.downcase == self.email.downcase
  end

  # A skip-email invite key does not prove ownership of its address.
  def email_token_matches?(token)
    is_email_invite? && emailed_status != self.class.emailed_status_types[:not_required] &&
      email_token.present? && token.present? &&
      ActiveSupport::SecurityUtils.secure_compare(email_token, token.to_s)
  end

  def domain_matches?(email)
    _, domain = email.split("@")
    self.domain == domain
  end

  def can_be_redeemed_by?(user)
    return false if !redeemable?
    return false if redeemed_by_user?(user)
    return true if domain.blank? && email.blank?
    return true if email.present? && email_matches?(user.email)
    domain.present? && domain_matches?(user.email)
  end

  def expired?
    expires_at < Time.zone.now
  end

  def link(with_email_token: false)
    if with_email_token
      "#{Discourse.base_url}/invites/#{invite_key}?t=#{email_token}"
    else
      "#{Discourse.base_url}/invites/#{invite_key}"
    end
  end

  def link_valid?
    invalidated_at.nil?
  end

  def self.generate(invited_by, opts = nil)
    opts ||= {}
    time_zone = Time.find_zone(invited_by&.user_option&.timezone) || Time.zone
    email = Email.downcase(opts[:email]) if opts[:email].present?

    raise UserExists.new(new.user_exists_error_msg(email)) if find_user_by_email(email)

    if email.present?
      invite =
        Invite
          .with_deleted
          .where(email: email, invited_by_id: invited_by.id)
          .order("created_at DESC")
          .first

      if invite && (invite.expired? || invite.deleted_at)
        invite.destroy
        invite = nil
      end
      email_digest = Digest::SHA256.hexdigest(email)
      RateLimiter.new(invited_by, "reinvites-per-day-#{email_digest}", 3, 1.day.to_i).performed!
    end

    emailed_status =
      if opts[:skip_email] ||
           (
             !opts[:admin_confirmed_at] &&
               invite&.emailed_status == emailed_status_types[:not_required]
           )
        emailed_status_types[:not_required]
      elsif opts[:emailed_status].present?
        opts[:emailed_status]
      elsif email.present?
        emailed_status_types[:pending]
      else
        emailed_status_types[:not_required]
      end

    if invite && !opts[:admin_confirmed_at]
      was_admin = invite.admin?
      invite.update_columns(
        created_at: Time.zone.now,
        updated_at: Time.zone.now,
        expires_at: opts[:expires_at] || time_zone.now + SiteSetting.invite_expiry_days.days,
        emailed_status: emailed_status,
        # update_columns skips validations, so the inviter checks from
        # ensure_valid_admin_invite / ensure_valid_moderator_invite have to be
        # re-applied here
        admin: !!opts[:admin] && !!invited_by&.admin?,
        admin_confirmed_at: nil,
        moderator: !!opts[:moderator] && !!invited_by&.staff?,
      )
    else
      create_args =
        opts.slice(
          :email,
          :description,
          :domain,
          :moderator,
          :admin,
          :admin_confirmed_at,
          :custom_message,
          :max_redemptions_allowed,
        )
      create_args[:invited_by] = invited_by
      create_args[:email] = email
      create_args[:emailed_status] = emailed_status
      create_args[:expires_at] = opts[:expires_at] ||
        time_zone.now + SiteSetting.invite_expiry_days.days

      invite =
        Invite.transaction do
          # A previously shared link must not gain admin privileges when reissued.
          invite&.trash!(invited_by)
          Invite.create!(create_args)
        end
    end

    DiscourseEvent.trigger(:admin_invite_created, invite) if invite.admin? && !was_admin

    if invite.admin? || invite.moderator?
      # staff invites never carry topic or group associations; clear any left
      # over from a reused member invite
      invite.topic_invites.destroy_all
      invite.invited_groups.destroy_all
    else
      topic_id = opts[:topic]&.id || opts[:topic_id]
      invite.topic_invites.find_or_create_by!(topic_id: topic_id) if topic_id.present?

      group_ids = opts[:group_ids]
      if group_ids.present?
        group_ids.each { |group_id| invite.invited_groups.find_or_create_by!(group_id: group_id) }
      end
    end

    if emailed_status == emailed_status_types[:pending]
      invite.update_column(:emailed_status, emailed_status_types[:sending])
      Jobs.enqueue(:invite_email, invite_id: invite.id, invite_to_topic: opts[:invite_to_topic])
    end

    AdminOnboarding.complete_step("invite_collaborators", invited_by)

    invite.reload
  end

  def redeem(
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
    return if !redeemable?

    InviteRedeemer.new(
      invite: self,
      email: email,
      username: username,
      name: name,
      password: password,
      user_custom_fields: user_custom_fields,
      ip_address: ip_address,
      session: session,
      email_token: email_token,
      email_verified: email_verified,
      redeeming_user: redeeming_user,
    ).redeem
  end

  def self.complete_private_topic_grants_for(user, email_verified:, except_invite: nil)
    invites = where(email: Email.downcase(user.email))
    invites = invites.where.not(id: except_invite.id) if except_invite

    pending = InvitedUser.where(user: user, private_topic_grants_pending: true).select(:invite_id)
    deferred_topics =
      TopicInvite.where(invite_id: invites.select(:id), deferred_recipient_id: user.id).select(
        :invite_id,
      )

    invites
      .where(id: pending)
      .or(invites.where(id: deferred_topics, redemption_count: 0))
      .find_each do |invite|
        InviteRedeemer.new(
          invite: invite,
          redeeming_user: user,
          email_verified: email_verified,
        ).complete_private_topic_grants
      end
  end

  def self.complete_deferred_grants_for_verified_email(user, except_invite: nil)
    complete_private_topic_grants_for(user, email_verified: true, except_invite:)
    return unless UpcomingChanges.enabled?(:admin_confirm_admin_invite_improvements)

    records = InvitedUser.where(user:, admin_grant_pending_email: Email.downcase(user.email))
    records = records.where.not(invite_id: except_invite.id) if except_invite
    records
      .includes(:invite)
      .find_each do |record|
        InviteRedeemer.new(
          invite: record.invite,
          email: record.admin_grant_pending_email,
          redeeming_user: user,
          email_verified: true,
        ).complete_admin_grant(record)
      end
  end

  def self.cancel_pending_private_topic_grants(topic, user)
    invites_for_topic = where(id: topic.topic_invites.select(:invite_id))
    pending = InvitedUser.where(user: user, private_topic_grants_pending: true).select(:invite_id)
    deferred_topics = topic.topic_invites.where(deferred_recipient_id: user.id)

    # Redemption and completion both lock the invite before writing grants.
    locked_ids =
      invites_for_topic
        .where(email: Email.downcase(user.email))
        .or(invites_for_topic.where(id: pending))
        .or(invites_for_topic.where(id: deferred_topics.select(:invite_id)))
        .order(:id)
        .lock
        .pluck(:id)

    topic
      .topic_invites
      .where(invite_id: pending)
      .or(deferred_topics)
      .where(invite_id: locked_ids)
      .delete_all
  end

  def self.redeem_for_existing_user(user)
    invite = Invite.where(email: Email.downcase(user.email)).find_each.find(&:redeemable?)
    InviteRedeemer.new(invite: invite, redeeming_user: user).redeem if invite.present?
    invite
  end

  def self.find_user_by_email(email)
    User.with_email(Email.downcase(email)).where(staged: false).first
  end

  def self.pending(inviter)
    Invite
      .distinct
      .joins("LEFT JOIN invited_users ON invites.id = invited_users.invite_id")
      .joins("LEFT JOIN users ON invited_users.user_id = users.id")
      .where(invited_by_id: inviter.id)
      .where("redemption_count < max_redemptions_allowed")
      .where("expires_at > ?", Time.zone.now)
      .order("invites.updated_at DESC")
  end

  def self.expired(inviter)
    Invite
      .distinct
      .joins("LEFT JOIN invited_users ON invites.id = invited_users.invite_id")
      .joins("LEFT JOIN users ON invited_users.user_id = users.id")
      .where(invited_by_id: inviter.id)
      .where("redemption_count < max_redemptions_allowed")
      .where("expires_at < ?", Time.zone.now)
      .order("invites.expires_at ASC")
  end

  def self.redeemed_users(inviter)
    InvitedUser
      .joins("LEFT JOIN invites ON invites.id = invited_users.invite_id")
      .includes(user: :user_stat)
      .where.not(user_id: nil)
      .where("invites.invited_by_id = ?", inviter.id)
      .order("invited_users.redeemed_at DESC")
      .references("invite")
      .references("user")
      .references("user_stat")
  end

  def self.invalidate_for_email(email)
    Invite.find_by(email: Email.downcase(email))&.invalidate_login_link!
  end

  def invalidate_login_link!
    update_attribute(:invalidated_at, Time.current)
    self
  end

  def invalidate!
    with_lock do
      invalidate_login_link!
      invited_users.where(private_topic_grants_pending: true).update_all(
        private_topic_grants_pending: false,
      )
      if admin_confirmed_at
        invited_users
          .where.not(admin_grant_pending_email: nil)
          .update_all(admin_grant_pending_email: nil)
      end
      topic_invites.where.not(deferred_recipient_id: nil).update_all(deferred_recipient_id: nil)
    end
    self
  end

  def resend_invite
    if admin_invite_improvements_enabled?
      return false if !redeemable?

      # Resending an authorized invite keeps the original expiration and recipient.
      Jobs.enqueue(:invite_email, invite_id: id)
      return true
    end

    update_columns(
      updated_at: Time.zone.now,
      invalidated_at: nil,
      expires_at: SiteSetting.invite_expiry_days.days.from_now,
      admin_confirmed_at: nil,
    )
    Jobs.enqueue(:invite_email, invite_id: id)
  end

  def limit_invites_per_day
    RateLimiter.new(invited_by, "invites-per-day", SiteSetting.max_invites_per_day, 1.day.to_i)
  end

  def self.base_directory
    Rails.public_path.join("uploads", "csv", RailsMultisite::ConnectionManagement.current_db).to_s
  end

  def ensure_max_redemptions_allowed
    if max_redemptions_allowed.nil?
      self.max_redemptions_allowed = 1
    else
      limit =
        (
          if invited_by&.staff?
            SiteSetting.invite_link_max_redemptions_limit
          else
            SiteSetting.invite_link_max_redemptions_limit_users
          end
        )

      if (admin? || moderator?) && max_redemptions_allowed != 1
        errors.add(:max_redemptions_allowed, I18n.t("invite.max_redemptions_allowed_one_staff"))
      elsif email.present? && max_redemptions_allowed != 1
        errors.add(:max_redemptions_allowed, I18n.t("invite.max_redemptions_allowed_one"))
      elsif !max_redemptions_allowed.between?(1, limit)
        errors.add(
          :max_redemptions_allowed,
          I18n.t("invite_link.max_redemptions_limit", max_limit: limit),
        )
      end
    end
  end

  def valid_redemption_count
    if redemption_count > max_redemptions_allowed
      errors.add(
        :redemption_count,
        I18n.t(
          "invite.redemption_count_less_than_max",
          max_redemptions_allowed: max_redemptions_allowed,
        ),
      )
    end
  end

  def ensure_valid_admin_invite
    # checked when the flag is set or the invite's reach changes (removing
    # the email or domain restriction widens who can redeem it), but not on
    # unrelated saves (e.g. marking the invite redeemed) so they don't fail
    # if the inviter has since been demoted
    if (
         new_record? || will_save_change_to_admin? || will_save_change_to_email? ||
           will_save_change_to_domain?
       ) && !invited_by&.admin?
      errors.add(:base, I18n.t("invite.admin_invite_requires_admin_inviter"))
    end
  end

  def ensure_valid_moderator_invite
    # checked when the flag is set or the invite's reach changes (removing
    # the email or domain restriction widens who can redeem it), but not on
    # unrelated saves (e.g. marking the invite redeemed) so they don't fail
    # if the inviter has since been demoted
    if (
         new_record? || will_save_change_to_moderator? || will_save_change_to_email? ||
           will_save_change_to_domain?
       ) && !invited_by&.staff?
      errors.add(:base, I18n.t("invite.moderator_invite_requires_staff_inviter"))
    end
  end

  def valid_domain
    return if domain.blank?

    domain.downcase!

    errors.add(:base, I18n.t("invite.domain_not_allowed_admin")) if domain !~ Invite::DOMAIN_REGEX
  end

  def user_exists_error_msg(email)
    error_key = SiteSetting.hide_email_address_taken? ? "generic_error_response" : "user_exists"

    I18n.t("invite.#{error_key}", email: CGI.escapeHTML(email))
  end
end

# == Schema Information
#
# Table name: invites
#
#  id                      :integer          not null, primary key
#  admin                   :boolean          default(FALSE), not null
#  admin_confirmed_at      :datetime
#  custom_message          :text
#  deleted_at              :datetime
#  description             :string(100)
#  domain                  :string
#  email                   :string
#  email_token             :string
#  emailed_status          :integer
#  expires_at              :datetime         not null
#  invalidated_at          :datetime
#  invite_key              :string(32)       not null
#  max_redemptions_allowed :integer          default(1), not null
#  moderator               :boolean          default(FALSE), not null
#  redemption_count        :integer          default(0), not null
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  deleted_by_id           :integer
#  invited_by_id           :integer          not null
#
# Indexes
#
#  index_invites_on_email_and_invited_by_id  (email,invited_by_id)
#  index_invites_on_emailed_status           (emailed_status)
#  index_invites_on_invite_key               (invite_key) UNIQUE
#  index_invites_on_invited_by_id            (invited_by_id)
#
