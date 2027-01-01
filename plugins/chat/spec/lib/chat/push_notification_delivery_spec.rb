# frozen_string_literal: true

RSpec.describe Jobs::DeliverPushNotification do
  fab!(:user)
  fab!(:channel) { Fabricate(:category_channel, threading_enabled: true) }
  fab!(:message) { Fabricate(:chat_message, chat_channel: channel) }
  fab!(:membership) do
    Fabricate(
      :user_chat_channel_membership,
      user: user,
      chat_channel: channel,
      notification_level: :always,
    )
  end

  before do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    Fabricate(:bound_push_subscription, user:)
    user.update!(last_seen_at: Time.zone.now)
  end

  def schedule_push(chat_message, type: :chat_message)
    PostAlerter.push_notification(
      user,
      {
        notification_type: Notification.types[type],
        chat_message_id: chat_message.id,
        post_url: chat_message.url,
        excerpt: chat_message.message,
      },
    )
    user.update!(last_seen_at: 1.hour.ago)
    described_class.jobs.last["args"].first.symbolize_keys
  end

  it "only sends messages that are still unread" do
    unread_args = schedule_push(message)
    PushNotificationPusher.expects(:push).once
    described_class.new.execute(unread_args)

    membership.mark_read!(message.id)
    described_class.new.execute(unread_args)
  end

  it "sends a push about a message that was already read, like a mention added in an edit" do
    membership.mark_read!(message.id)
    args = schedule_push(message)

    PushNotificationPusher.expects(:push).once
    described_class.new.execute(args)
  end

  it "uses the thread's read state for replies" do
    thread = Fabricate(:chat_thread, channel:)
    reply = Fabricate(:chat_message, chat_channel: channel, thread:)
    thread_membership = thread.add(user)
    args = schedule_push(reply)

    PushNotificationPusher.expects(:push).once
    membership.mark_read!(reply.id)
    described_class.new.execute(args)

    thread_membership.mark_read!(reply.id)
    described_class.new.execute(args)
  end

  it "drops replies in a thread the user hasn't joined if they stay active, as reading isn't tracked" do
    thread = Fabricate(:chat_thread, channel:)
    reply = Fabricate(:chat_message, chat_channel: channel, thread:)
    args = schedule_push(reply)
    user.update!(last_seen_at: Time.zone.now)

    PushNotificationPusher.expects(:push).never
    described_class.new.execute(args)
  end

  it "delivers unread broadcasts to active channel members who haven't joined the thread" do
    thread = Fabricate(:chat_thread, channel:)
    reply = Fabricate(:chat_message, chat_channel: channel, thread:, broadcasted: true)
    args = schedule_push(reply)
    user.update!(last_seen_at: Time.zone.now)

    PushNotificationPusher.expects(:push).once
    described_class.new.execute(args)
  end

  it "skips a broadcast read in the channel by a thread member" do
    thread = Fabricate(:chat_thread, channel:)
    reply = Fabricate(:chat_message, chat_channel: channel, thread:, broadcasted: true)
    thread.add(user)
    args = schedule_push(reply)
    membership.mark_read!(reply.id)

    PushNotificationPusher.expects(:push).never
    described_class.new.execute(args)
  end

  it "skips a broadcast read in the thread" do
    thread = Fabricate(:chat_thread, channel:)
    reply = Fabricate(:chat_message, chat_channel: channel, thread:, broadcasted: true)
    thread_membership = thread.add(user)
    args = schedule_push(reply)
    thread_membership.mark_read!(reply.id)

    PushNotificationPusher.expects(:push).never
    described_class.new.execute(args)
  end

  it "skips a push when the recipient mutes the channel during the wait" do
    args = schedule_push(message)
    membership.update!(muted: true)

    PushNotificationPusher.expects(:push).never
    described_class.new.execute(args)
  end

  context "when the recipient mutes the thread during the wait" do
    fab!(:thread) { Fabricate(:chat_thread, channel:) }

    before { thread.add(user) }

    def deliver_after_muting(type: :chat_message, broadcasted: false)
      reply = Fabricate(:chat_message, chat_channel: channel, thread:, broadcasted:)
      args = schedule_push(reply, type:)
      thread.membership_for(user).update!(notification_level: :muted)
      described_class.new.execute(args)
    end

    it "skips the push" do
      PushNotificationPusher.expects(:push).never
      deliver_after_muting
    end

    it "still delivers a reply that was also sent to the channel" do
      PushNotificationPusher.expects(:push).once
      deliver_after_muting(broadcasted: true)
    end

    it "still delivers a mention" do
      PushNotificationPusher.expects(:push).once
      deliver_after_muting(type: :chat_mention)
    end
  end

  it "only delivers mentions after switching from all messages to mentions only" do
    ordinary = schedule_push(message)
    user.update!(last_seen_at: Time.zone.now)
    mention = schedule_push(Fabricate(:chat_message, chat_channel: channel), type: :chat_mention)
    membership.update!(notification_level: :mention)

    PushNotificationPusher
      .expects(:push)
      .with(user, has_entry("notification_type", Notification.types[:chat_mention]))
      .once
    described_class.new.execute(ordinary)
    described_class.new.execute(mention)
  end

  it "skips a push when the recipient leaves the channel during the wait" do
    args = schedule_push(message)
    Chat::LeaveChannel.call(guardian: user.guardian, params: { channel_id: channel.id })

    PushNotificationPusher.expects(:push).never
    described_class.new.execute(args)
  end

  it "still delivers a direct message mention to a recipient who doesn't follow the conversation" do
    dm_channel = Fabricate(:direct_message_channel, users: [user, Fabricate(:user)])
    dm_channel.membership_for(user).update!(following: false)
    args = schedule_push(Fabricate(:chat_message, chat_channel: dm_channel), type: :chat_mention)

    PushNotificationPusher.expects(:push).once
    described_class.new.execute(args)
  end

  it "respects disabled channel notifications even for a previously read message" do
    membership.mark_read!(message.id)
    args = schedule_push(message)
    membership.update!(notification_level: :never)

    PushNotificationPusher.expects(:push).never
    described_class.new.execute(args)
  end

  it "skips messages when the recipient disables chat" do
    args = schedule_push(message)
    user.user_option.update!(chat_enabled: false)

    PushNotificationPusher.expects(:push).never
    described_class.new.execute(args)
  end

  it "skips messages when the recipient loses chat access during the wait" do
    args = schedule_push(message)
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:staff]

    PushNotificationPusher.expects(:push).never
    described_class.new.execute(args)
  end

  it "skips messages that were deleted or are no longer visible" do
    args = schedule_push(message)
    PushNotificationPusher.expects(:push).never

    message.trash!
    described_class.new.execute(args)

    message.recover!
    channel.update!(chatable: Fabricate(:private_category, group: Fabricate(:group)))
    described_class.new.execute(args)
  end
end
