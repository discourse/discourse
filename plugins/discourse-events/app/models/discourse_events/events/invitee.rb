# frozen_string_literal: true

module DiscourseEvents
  module Events
    class Invitee < ActiveRecord::Base
      class EventFullError < StandardError
      end

      self.table_name = "discourse_post_event_invitees"

      belongs_to :event, foreign_key: :post_id
      belongs_to :user

      default_scope do
        joins(:user)
          .includes(:user)
          .merge(User.not_suspended)
          .merge(User.not_silenced)
          .merge(User.not_staged)
          .where.not(users: { id: nil })
      end
      scope :with_status, ->(status) { where(status: Invitee.statuses[status]) }
      scope :matching_username,
            ->(filter) do
              where(
                "LOWER(users.username) LIKE :filter",
                filter: "%#{sanitize_sql_like(filter.downcase)}%",
              )
            end

      before_save :clear_recurring_unless_going,
                  if: -> { will_save_change_to_status? || will_save_change_to_recurring? }
      after_destroy :reset_topic_tracking!
      after_commit :sync_chat_channel_members

      def self.statuses
        @statuses ||= Enum.new(going: 0, interested: 1, not_going: 2)
      end

      def self.create_attendance!(
        user_id,
        post_id,
        status,
        recurring: false,
        acting_user: nil,
        current_occurrence_key: nil
      )
        status = status.to_sym
        event = Event.find(post_id)

        invitee =
          event.with_lock(requires_new: true) do
            event.ensure_current_occurrence!(current_occurrence_key)
            existing = find_by(post_id:, user_id:)
            return existing if existing&.status && !recurring
            invitee = existing || new(event:, user_id:)
            invitee.persist_attendance!(status, recurring:)
            invitee
          end
        invitee.publish_attendance_change!(acting_user:)
        invitee
      rescue ActiveRecord::RecordNotUnique
        # multiple attendances may be created concurrently — return the winning row
        find_by(post_id:, user_id:)
      end

      def update_attendance!(
        status,
        recurring: false,
        acting_user: nil,
        current_occurrence_key: nil
      )
        status = status&.to_sym
        event = self.event

        event.with_lock do
          event.ensure_current_occurrence!(current_occurrence_key)
          reload
          persist_attendance!(status, recurring:)
        end
        publish_attendance_change!(acting_user:)
        self
      end

      # The caller holds the event row lock across invitee lookup and this write.
      def persist_attendance!(status, recurring:)
        recurring = recurring && status == :going
        OccurrenceResponse.ensure_series_capacity!(event, user_id) if recurring && !recurring?
        raise EventFullError if status == :going && !going? && event.at_capacity?

        existing = persisted?
        update!(status: self.class.statuses[status], recurring:)
        if existing && event.recurring?
          OccurrenceResponse.where(invitee: self, starts_at: event.starts_at).delete_all
        end
      end

      def going?
        status == Invitee.statuses[:going]
      end

      def publish_attendance_change!(acting_user:)
        event.publish_update!
        update_topic_tracking!
        publish_status_changed!(acting_user:)
      end

      def publish_status_changed!(acting_user:)
        DiscourseEvent.trigger(
          :discourse_calendar_post_event_invitee_status_changed,
          self,
          acting_user:,
        )
      end

      def self.extract_uniq_usernames(groups)
        User.real.where(
          id: GroupUser.where(group_id: Group.where(name: groups).select(:id)).select(:user_id),
        )
      end

      def self.reset_topic_tracking!(user_ids:, topic_id:)
        user_ids = Array(user_ids)
        return if user_ids.empty? || topic_id.nil?

        TopicUser
          .where(topic_id:, user_id: user_ids)
          .where(
            notification_level: [
              TopicUser.notification_levels[:watching],
              TopicUser.notification_levels[:tracking],
            ],
          )
          .update_all(
            notification_level: TopicUser.notification_levels[:regular],
            notifications_reason_id: TopicUser.notification_reasons[:user_changed],
            notifications_changed_at: Time.zone.now,
          )
      end

      def sync_chat_channel_members
        return if !event.chat_enabled?
        ChatChannelSync.sync(event)
      end

      def update_topic_tracking!
        tracking = :regular

        case status
        when Invitee.statuses[:going]
          tracking = :watching
        when Invitee.statuses[:interested]
          tracking = :tracking
        end

        change_topic_tracking!(tracking)
      end

      def reset_topic_tracking!
        self.class.reset_topic_tracking!(user_ids: user_id, topic_id: event&.post&.topic_id)
      end

      private

      def change_topic_tracking!(tracking)
        topic = event&.post&.topic
        return if topic.nil?

        TopicUser.change(
          user_id,
          topic.id,
          notification_level: TopicUser.notification_levels[tracking],
        )
      end

      def clear_recurring_unless_going
        self.recurring = false unless going?
      end
    end
  end
end

# == Schema Information
#
# Table name: discourse_post_event_invitees
#
#  id         :bigint           not null, primary key
#  notified   :boolean          default(FALSE), not null
#  recurring  :boolean          default(FALSE), not null
#  status     :integer
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  post_id    :integer          not null
#  user_id    :integer          not null
#
# Indexes
#
#  discourse_post_event_invitees_post_id_user_id_idx  (post_id,user_id) UNIQUE
#
