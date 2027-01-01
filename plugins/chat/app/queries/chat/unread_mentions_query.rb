# frozen_string_literal: true

module Chat
  class UnreadMentionsQuery
    def self.to_sql(user:, channel_ids: nil)
      type = ::Notification.types[:chat_mention]
      candidates = ::Notification.where(user_id: user.id, notification_type: type, read: false)
      candidates = candidates.where(<<~SQL, channel_ids:) if channel_ids.present?
        #{::Notification::Feed.data_id("chat_channel_id")} IN (:channel_ids)
      SQL
      return ::Notification.where("FALSE").to_sql if !candidates.exists?

      user.notification_feed.notifications(types: [type], state: :unread).to_sql
    end
  end
end
