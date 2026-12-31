# frozen_string_literal: true

class EmailToken < ActiveRecord::Base
  class TokenAccessError < StandardError
  end

  belongs_to :user

  attr_accessor :skip_expire_tokens

  validates :user_id, :email, :token_hash, presence: true

  scope :unconfirmed, -> { where(confirmed: false) }
  scope :active,
        -> do
          where(expired: false).where(
            "created_at >= ?",
            SiteSetting.email_token_valid_hours.hours.ago,
          )
        end

  after_initialize do
    if token_hash.blank?
      @token ||= SecureRandom.hex
      self.token_hash = self.class.hash_token(@token)
    end
  end

  after_create :expire_previous_tokens, unless: :skip_expire_tokens

  before_validation { self.email = email.downcase if email }

  before_save do
    Discourse.deprecate("EmailToken#scope cannot be empty.", output_in_test: true) if scope.blank?
  end

  def self.scopes
    @scopes ||= Enum.new(signup: 1, password_reset: 2, email_login: 3, email_update: 4)
  end

  def token
    raise TokenAccessError.new if @token.blank?

    @token
  end

  def self.confirm(
    token,
    scope: nil,
    skip_reviewable: false,
    keep_password: false,
    preserve_associated_account_id: nil
  )
    User.transaction(requires_new: true) do
      email_token = confirmable(token, scope: scope)
      return if email_token.blank?

      user = email_token.user
      user.lock!
      email_token = confirmable(token, scope: scope)
      return if email_token.blank?
      if scope.in?([scopes[:signup], scopes[:email_login], scopes[:password_reset]]) &&
           !user.user_emails.where(email: email_token.email).exists?
        return
      end

      user.send_welcome_message = !user.active?
      user.keep_password_on_activation = keep_password
      user.verified_associated_account_id = preserve_associated_account_id
      user.email = email_token.email
      user.active = true
      user.custom_fields.delete("activation_reminder")
      user.save!
      email_token.update!(confirmed: true)
      user.create_reviewable if !skip_reviewable
      user.set_automatic_groups
      DiscourseEvent.trigger(:user_confirmed_email, user, scope)
      if scope == EmailToken.scopes[:signup] &&
           !InviteRedeemer.redemption_in_progress_for?(user.email) &&
           !InvitedUser.exists?(user_id: user.id)
        Invite.redeem_for_existing_user(user)
      elsif scope.in?(
            [
              EmailToken.scopes[:signup],
              EmailToken.scopes[:password_reset],
              EmailToken.scopes[:email_login],
            ],
          )
        # Password reset invalidates the invite after confirmation, so finish grants here.
        Invite.complete_private_topic_grants_for(user, email_verified: true)
      end

      user.reload
    end
  rescue ActiveRecord::RecordInvalid
    # If the user's email is already taken, just return nil (failure)
  end

  def self.confirmable(token, scope: nil)
    return nil if token.blank?

    relation = unconfirmed.active.includes(:user).where(token_hash: hash_token(token))

    # TODO(2022-01-01): All email tokens should have scopes by now
    if !scope
      relation.first
    else
      relation.where(scope: scope).first || relation.where(scope: nil).first
    end
  end

  def self.enqueue_signup_email(email_token, to_address: nil)
    Jobs.enqueue(
      :critical_user_email,
      type: "signup",
      user_id: email_token.user_id,
      email_token: email_token.token,
      to_address: to_address,
    )
  end

  def self.hash_token(token)
    Digest::SHA256.hexdigest(token)
  end

  private

  def expire_previous_tokens
    EmailToken
      .where(user_id: user_id)
      .where(scope: [nil, scope])
      .where.not(id: id)
      .update_all(expired: true)
  end
end

# == Schema Information
#
# Table name: email_tokens
#
#  id         :integer          not null, primary key
#  confirmed  :boolean          default(FALSE), not null
#  email      :string           not null
#  expired    :boolean          default(FALSE), not null
#  scope      :integer
#  token_hash :string           not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  user_id    :integer          not null
#
# Indexes
#
#  index_email_tokens_on_token_hash  (token_hash) UNIQUE
#  index_email_tokens_on_user_id     (user_id)
#
