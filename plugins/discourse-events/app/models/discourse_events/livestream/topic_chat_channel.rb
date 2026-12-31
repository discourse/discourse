# frozen_string_literal: true

module DiscourseEvents
  module Livestream
    class TopicChatChannel < ActiveRecord::Base
      self.table_name = "livestream_topic_chat_channels"
      belongs_to :topic
      belongs_to :chat_channel, class_name: "Chat::Channel", dependent: :destroy

      # The event lives on the topic's first post. `posts` is joined without its
      # default scope so trashing the topic does not reopen its chat. Both joins
      # are outer joins so a channel whose event is gone still matches.
      EVENT_JOIN_SQL = <<~SQL
        LEFT JOIN posts ON posts.topic_id = livestream_topic_chat_channels.topic_id
          AND posts.post_number = 1
        LEFT JOIN discourse_post_event_events AS events ON events.id = posts.id
      SQL

      # Channels that no longer follow their category's audience: those of
      # private events, and those whose event was removed. The latter cannot
      # tell what audience the event had, so only staff keep access to them.
      scope :audience_restricted,
            -> do
              joins(EVENT_JOIN_SQL).where(
                "events.id IS NULL OR events.status = ?",
                DiscourseEvents::Events::Event.statuses[:private],
              )
            end

      # Restricted channels whose audience excludes `user`. Staff keep access so
      # they can moderate, and the system user posts the reference message.
      def self.inaccessible_to(user)
        return none if user.present? && (user.staff? || user.is_system_user?)

        channels = audience_restricted
        return channels if user.blank?

        channels.where(<<~SQL, user_id: user.id)
            NOT EXISTS (
              SELECT 1
              FROM group_users
              INNER JOIN groups ON groups.id = group_users.group_id
              WHERE group_users.user_id = :user_id
                AND groups.name = ANY(events.raw_invitees)
            )
          SQL
      end

      # Returns nil when the channel follows its category, otherwise the invited
      # group names of its event, which are empty once the event is gone.
      def self.restricted_audience_for(chat_channel_id)
        event_ids = audience_restricted.where(chat_channel_id:).limit(1).pluck("events.id")
        return if event_ids.empty?
        return [] if event_ids.first.nil?

        DiscourseEvents::Events::Event.where(id: event_ids.first).pick(:raw_invitees).to_a
      end

      # Groups the event invites that can also reach the channel's category. In
      # an unrestricted category every invitee can read it, so the invited
      # groups are the audience on their own.
      def self.audience_group_ids(invited_group_names, category)
        invited_group_ids = Group.where(name: invited_group_names).ids
        return invited_group_ids if !category.read_restricted?

        invited_group_ids & category_group_ids(category)
      end

      # Invitees who reach the category through a group the event does not
      # invite. MessageBus ORs its user and group audiences, so a group-level
      # intersection cannot address them; they are named individually instead.
      def self.audience_user_ids(invited_group_names, category, covered_group_ids: [])
        return [] if !category.read_restricted?

        invited_group_ids = Group.where(name: invited_group_names).ids
        return [] if invited_group_ids.empty?

        users = User.real.where(id: GroupUser.where(group_id: invited_group_ids).select(:user_id))
        users = in_groups(users, category_group_ids(category))
        users = in_groups(users, Chat.allowed_group_ids)
        if covered_group_ids.present?
          users = users.where.not(id: GroupUser.where(group_id: covered_group_ids).select(:user_id))
        end
        users.pluck(:id)
      end

      # Mirrors Guardian#can_post_in_category? for the channel's category, and
      # Guardian#can_chat?, which can_join_chat_channel? also requires.
      def self.in_groups(users, group_ids)
        everyone = Group::AUTO_GROUPS[:everyone]
        return users if group_ids.include?(Group::AUTO_GROUPS[:logged_in_users])
        if group_ids.include?(everyone) &&
             !SiteSetting.granular_anonymous_and_logged_in_groups_permissions
          return users
        end

        users.where(id: GroupUser.where(group_id: group_ids).select(:user_id))
      end

      def self.category_group_ids(category)
        category
          .category_groups
          .where(permission_type: CategoryGroup.permission_types.values_at(:full, :create_post))
          .pluck(:group_id)
      end

      def untranscribed_messages(before: nil)
        messages =
          chat_channel
            .chat_messages
            .excluding_deleted_threads
            .where.not(id: reference_message_id)
            .where("chat_messages.id > ?", last_transcribed_message_id.to_i)
            .includes(:user, :chat_channel)
        before ? messages.where("chat_messages.created_at < ?", before) : messages
      end
    end
  end
end

# == Schema Information
#
# Table name: livestream_topic_chat_channels
#
#  id                          :bigint           not null, primary key
#  closed_on_event_end         :boolean          default(FALSE), not null
#  created_at                  :datetime         not null
#  updated_at                  :datetime         not null
#  chat_channel_id             :bigint           not null
#  last_transcribed_message_id :bigint
#  reference_message_id        :bigint
#  topic_id                    :bigint           not null
#
# Indexes
#
#  index_livestream_topic_chat_channels_on_chat_channel_id  (chat_channel_id)
#  unique_livestream_topic_chat_channels                    (topic_id,chat_channel_id) UNIQUE
#
