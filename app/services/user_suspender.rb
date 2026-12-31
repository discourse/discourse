# frozen_string_literal: true

class UserSuspender
  SUSPENSION_EXPIRY_CONTEXT = "suspension_expired"
  TIMESTAMP_PRECISION = 6

  attr_reader :user_history

  def self.expire(user, suspended_at:, suspended_till:)
    actor = Discourse.system_user

    user.with_lock(requires_new: true) do
      return if user.suspended_at != suspended_at || user.suspended_till != suspended_till
      return if user.suspended?

      context = [
        SUSPENSION_EXPIRY_CONTEXT,
        suspended_at.utc.iso8601(TIMESTAMP_PRECISION),
        suspended_till.utc.iso8601(TIMESTAMP_PRECISION),
      ].join(":")
      return if user.user_histories.where(context: context).exists?

      StaffActionLogger.new(actor).log_user_unsuspend(user, context: context)
      DiscourseEvent.trigger(:user_unsuspended, user: user, by_user: actor)
    end
  end

  def self.unsuspend(user, by_user:, reviewable_id: nil)
    user.with_lock(requires_new: true) do
      return if user.suspended_till.nil?

      user.update!(suspended_at: nil, suspended_till: nil)
      log_opts = reviewable_id ? { reviewable_id: } : {}
      StaffActionLogger.new(by_user).log_user_unsuspend(user, log_opts)

      DiscourseEvent.trigger(:user_unsuspended, user: user, by_user: by_user)
    end
  end

  def initialize(
    user,
    suspended_till:,
    reason:,
    by_user:,
    reason_key: nil,
    message: nil,
    post_id: nil,
    reviewable_id: nil,
    community_rule: nil
  )
    @user = user
    @suspended_till = suspended_till
    @reason = reason
    @reason_key = reason_key
    @by_user = by_user
    @message = message
    @post_id = post_id
    @reviewable_id = reviewable_id
    @community_rule = community_rule
  end

  def suspend
    suspended_at = DateTime.now

    @user.suspended_till = @suspended_till
    @user.suspended_at = suspended_at

    @user.transaction do
      @user.save!

      @user_history =
        StaffActionLogger.new(@by_user).log_user_suspend(
          @user,
          @reason,
          message: @message,
          post_id: @post_id,
          reviewable_id: @reviewable_id,
        )
    end
    @user.log_out!

    Jobs.enqueue_at(
      @user.suspended_till,
      :user_suspension_expired,
      user_id: @user.id,
      suspended_at: @user.suspended_at.iso8601(TIMESTAMP_PRECISION),
      suspended_till: @user.suspended_till.iso8601(TIMESTAMP_PRECISION),
    )

    if @message.present? || SiteSetting.dsa_reporting_enabled
      email_options = {
        type: "account_suspended",
        user_id: @user.id,
        user_history_id: @user_history.id,
      }
      email_options.merge!(reason_key: @reason_key, message: @message) if @reason_key
      email_options[:community_rule] = @community_rule if @community_rule
      Jobs.enqueue(Jobs::CriticalUserEmail, email_options)
    end

    DiscourseEvent.trigger(
      :user_suspended,
      user: @user,
      by_user: @by_user,
      reason: @reason,
      message: @message,
      user_history: @user_history,
      post_id: @post_id,
      suspended_till: @suspended_till,
      suspended_at: suspended_at,
    )
    nil
  end
end
