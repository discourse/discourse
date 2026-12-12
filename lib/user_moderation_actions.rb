# frozen_string_literal: true

class UserModerationActions
  MAX_DURATION_DAYS = 36_500
  PERMISSIONS = {
    suspend: :can_suspend?,
    unsuspend: :can_unsuspend?,
    silence: :can_silence_user?,
    unsilence: :can_unsilence_user?,
  }.freeze
  Change = Data.define(:before, :after, :service_result)

  class RestrictionNotApplied < StandardError
  end

  RestrictionChanged = Class.new(StandardError)

  def self.change(
    guardian:,
    user:,
    operation:,
    duration_days: nil,
    reason: nil,
    message: nil,
    reviewable_id: nil,
    raise_on_failure: false
  )
    guardian.ensure_is_staff!
    raise Discourse::InvalidAccess unless user

    change = nil
    user.with_lock(requires_new: true) do
      raise Discourse::InvalidAccess unless guardian.public_send(PERMISSIONS.fetch(operation), user)

      yield user if block_given?
      before = state(user)
      service_result =
        case operation
        when :suspend, :silence
          set_restriction(
            operation,
            guardian:,
            user:,
            duration_days:,
            reason:,
            message:,
            reviewable_id:,
            raise_on_failure:,
          )
        when :unsuspend
          UserSuspender.unsuspend(user, by_user: guardian.user)
          nil
        when :unsilence
          if user.silenced_till.present?
            UserSilencer.unsilence(user, guardian.user, { reviewable_id: })
          end
          nil
        end

      if service_result&.failure?
        change = Change.new(before:, after: before, service_result:)
        raise ActiveRecord::Rollback
      end

      after = state(user.reload)
      verified =
        case operation
        when :suspend
          after[:suspended]
        when :silence
          after[:silenced]
        when :unsuspend
          !after[:suspended]
        when :unsilence
          !after[:silenced]
        end
      raise RestrictionNotApplied unless verified

      change = Change.new(before:, after:, service_result:)
    end
    change
  end

  def self.restriction_snapshot(user, operation)
    started_at, ends_at =
      case operation
      when :unsuspend
        [user.suspended_at, user.suspended_till]
      when :unsilence
        [user.silenced_at, user.silenced_till]
      end
    { "started_at" => started_at&.utc&.iso8601(6), "ends_at" => ends_at&.utc&.iso8601(6) }
  end

  def self.state(user)
    {
      id: user.id,
      username: user.username,
      suspended: user.suspended?,
      suspended_at: user.suspended_at,
      suspended_till: user.suspended_till,
      silenced: user.silenced?,
      silenced_at: user.silenced_at,
      silenced_till: user.silenced_till,
    }
  end
  private_class_method :state

  def self.set_restriction(
    operation,
    guardian:,
    user:,
    duration_days:,
    reason:,
    message:,
    reviewable_id:,
    raise_on_failure:
  )
    unless duration_days.is_a?(Integer) && duration_days.between?(1, MAX_DURATION_DAYS)
      raise Discourse::InvalidParameters.new(:duration_days)
    end

    if operation == :suspend
      service = User::Suspend
      end_key = :suspend_until
    else
      service = User::Silence
      end_key = :silenced_till
    end

    params = {
      user_id: user.id,
      reason:,
      message:,
      reviewable_id:,
      end_key => duration_days.days.from_now,
    }
    service.call(guardian:, params:, options: { raise_on_failure: })
  end
  private_class_method :set_restriction
end
