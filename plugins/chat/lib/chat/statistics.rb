# frozen_string_literal: true

module Chat
  class Statistics
    def self.about_messages
      messages = Chat::Message.with_deleted_threads
      {
        last_day: messages.where("created_at > ?", 1.day.ago).count,
        "7_days": messages.where("created_at > ?", 7.days.ago).count,
        "30_days": messages.where("created_at > ?", 30.days.ago).count,
        previous_30_days:
          messages.where("created_at BETWEEN ? AND ?", 60.days.ago, 30.days.ago).count,
        count: messages.count,
      }
    end

    def self.about_channels
      {
        last_day: Chat::Channel.where(status: :open).where("created_at > ?", 1.day.ago).count,
        "7_days": Chat::Channel.where(status: :open).where("created_at > ?", 7.days.ago).count,
        "30_days": Chat::Channel.where(status: :open).where("created_at > ?", 30.days.ago).count,
        previous_30_days:
          Chat::Channel
            .where(status: :open)
            .where("created_at BETWEEN ? AND ?", 60.days.ago, 30.days.ago)
            .count,
        count: Chat::Channel.where(status: :open).count,
      }
    end

    def self.about_users
      messages = Chat::Message.with_deleted_threads
      {
        last_day: messages.where("created_at > ?", 1.day.ago).distinct.count(:user_id),
        "7_days": messages.where("created_at > ?", 7.days.ago).distinct.count(:user_id),
        "30_days": messages.where("created_at > ?", 30.days.ago).distinct.count(:user_id),
        previous_30_days:
          messages
            .where("created_at BETWEEN ? AND ?", 60.days.ago, 30.days.ago)
            .distinct
            .count(:user_id),
        count: messages.distinct.count(:user_id),
      }
    end

    def self.channel_messages
      query =
        Chat::Message
          .with_deleted_threads
          .joins(:chat_channel)
          .where.not(chat_channel: { type: "DirectMessageChannel" })

      {
        last_day: query.where("chat_messages.created_at > ?", 1.day.ago).count,
        "7_days": query.where("chat_messages.created_at > ?", 7.days.ago).count,
        "28_days": query.where("chat_messages.created_at > ?", 28.days.ago).count,
        "30_days": query.where("chat_messages.created_at > ?", 30.days.ago).count,
        count: query.count,
      }
    end

    def self.direct_messages
      query =
        Chat::Message
          .with_deleted_threads
          .joins(:chat_channel)
          .where(chat_channel: { type: "DirectMessageChannel" })

      {
        last_day: query.where("chat_messages.created_at > ?", 1.day.ago).count,
        "7_days": query.where("chat_messages.created_at > ?", 7.days.ago).count,
        "28_days": query.where("chat_messages.created_at > ?", 28.days.ago).count,
        "30_days": query.where("chat_messages.created_at > ?", 30.days.ago).count,
        count: query.count,
      }
    end

    def self.open_channels_with_threads_enabled
      query = Chat::Channel.where(threading_enabled: true, status: :open)

      { last_day: 0, "7_days": 0, "28_days": 0, "30_days": 0, count: query.count }
    end

    def self.threaded_messages
      query = Chat::Message.with_deleted_threads.where.not(thread: nil)

      {
        last_day: query.where("chat_messages.created_at > ?", 1.day.ago).count,
        "7_days": query.where("chat_messages.created_at > ?", 7.days.ago).count,
        "28_days": query.where("chat_messages.created_at > ?", 28.days.ago).count,
        "30_days": query.where("chat_messages.created_at > ?", 30.days.ago).count,
        count: query.count,
      }
    end

    def self.monthly
      start_of_month = Time.zone.now.beginning_of_month
      messages = Chat::Message.with_deleted_threads
      {
        messages: messages.where("created_at > ?", start_of_month).count,
        channels: Chat::Channel.where(status: :open).where("created_at > ?", start_of_month).count,
        users: messages.where("created_at > ?", start_of_month).distinct.count(:user_id),
      }
    end
  end
end
