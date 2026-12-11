# frozen_string_literal: true

class User::Action::SuspendAll < Service::ActionBase
  option :users, []
  option :actor
  option :params
  option :raise_on_failure, default: -> { false }
  option :community_rule, optional: true

  delegate :message,
           :post_id,
           :suspend_until,
           :reason,
           :reason_key,
           :reviewable_id,
           to: :params,
           private: true

  def call
    suspended_users.first.try(:user_history).try(:details)
  end

  private

  def suspended_users
    users.map do |user|
      UserSuspender.new(
        user,
        suspended_till: suspend_until,
        reason: reason,
        reason_key:,
        by_user: actor,
        message: message,
        post_id: post_id,
        reviewable_id: reviewable_id,
        community_rule: (community_rule if user.id == params.user_id),
      ).tap(&:suspend)
    rescue => err
      raise if raise_on_failure
      Discourse.warn_exception(err, message: "failed to suspend user with ID #{user.id}")
    end
  end
end
