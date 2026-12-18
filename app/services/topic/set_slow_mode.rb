# frozen_string_literal: true

class Topic::SetSlowMode
  include Service::Base

  params do
    attribute :topic_id, :integer
    attribute :seconds, :integer
    attribute :enabled_until, :string
    attribute :allowed_group_ids, :array
    attribute :notice, :string

    before_validation do
      self.allowed_group_ids =
        if allowed_group_ids.present?
          Array.wrap(allowed_group_ids).reject(&:blank?).map(&:to_i).uniq
        else
          []
        end

      self.notice = notice.to_s.strip.presence
    end

    validates :topic_id, presence: true
    validates :seconds,
              presence: true,
              numericality: {
                only_integer: true,
                greater_than_or_equal_to: 0,
              }
    validates :notice,
              length: {
                maximum: TopicSlowMode::MAX_NOTICE_LENGTH,
              },
              allow_blank: true,
              if: :enabled?

    def enabled?
      seconds.to_i > 0
    end
  end

  model :topic
  policy :can_moderate_topic
  policy :can_edit_existing_rules
  model :allowed_groups, optional: true
  policy :allowed_groups_valid

  transaction do
    step :update_topic
    step :update_settings
    step :update_timer
    step :log_action
  end

  step :publish_change

  private

  def fetch_topic(params:)
    Topic.find_by(id: params.topic_id)
  end

  def can_moderate_topic(guardian:, topic:)
    guardian.can_moderate?(topic)
  end

  # Non-staff moderators would silently drop allowed groups they can't see.
  def can_edit_existing_rules(guardian:, topic:)
    return true if guardian.is_staff?

    group_ids = topic.topic_slow_mode&.allowed_group_ids
    return true if group_ids.blank?

    Group.visible_groups(guardian.user).where(id: group_ids).count == group_ids.size
  end

  def fetch_allowed_groups(guardian:, params:)
    return [] if !params.enabled? || params.allowed_group_ids.empty?

    Group.visible_groups(guardian.user).where(id: params.allowed_group_ids).order(:name).to_a
  end

  def allowed_groups_valid(params:, allowed_groups:)
    return true if !params.enabled? || params.allowed_group_ids.empty?

    allowed_groups.length == params.allowed_group_ids.length
  end

  def update_topic(topic:, params:)
    topic.update!(slow_mode_seconds: params.seconds)
  end

  def update_settings(topic:, params:, allowed_groups:)
    if !params.enabled? || (allowed_groups.empty? && params.notice.blank?)
      topic.topic_slow_mode&.destroy!
      topic.association(:topic_slow_mode).reset
      return
    end

    slow_mode = topic.topic_slow_mode || topic.build_topic_slow_mode
    slow_mode.update!(allowed_group_ids: allowed_groups.map(&:id), notice: params.notice)
  end

  def update_timer(guardian:, topic:, params:)
    slow_mode_type = TopicTimer.types[:clear_slow_mode]
    timer = TopicTimer.find_by(topic:, status_type: slow_mode_type)
    enabled_until = params.enabled? && params.enabled_until.present? ? params.enabled_until : nil

    topic.set_or_create_timer(slow_mode_type, enabled_until, by_user: timer&.user || guardian.user)
    context[:enabled_until] = enabled_until
  end

  def log_action(guardian:, topic:, params:, allowed_groups:, enabled_until:)
    StaffActionLogger.new(guardian.user).log_topic_slow_mode(
      topic,
      enabled: params.enabled?,
      seconds: params.seconds,
      until: enabled_until,
      allowed_groups: allowed_groups.map(&:name),
      notice: params.enabled? ? params.notice : nil,
    )
  end

  def publish_change(topic:)
    DB.after_commit do
      MessageBus.publish(
        "/topic/#{topic.id}",
        { reload_topic: true },
        topic.secure_audience_publish_messages,
      )
    end
  end
end
