# frozen_string_literal: true

RSpec.describe Jobs::Chat::NotifyWatching do
  fab!(:user1, :user)
  fab!(:user2, :user)
  fab!(:user3, :user)
  fab!(:group)
  subject(:run_job) { described_class.new.execute(chat_message_id: message.id, except_user_ids:) }

  let(:except_user_ids) { [] }
  let(:notification_messages) do
    MessageBus
      .track_publish { run_job }
      .filter do |published_message|
        published_message.channel == "/chat/notification-alert/#{user2.id}"
      end
  end

  before do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
  end

  context "for a category channel" do
    fab!(:channel, :category_channel)
    fab!(:membership1) do
      Fabricate(:user_chat_channel_membership, user: user1, chat_channel: channel)
    end
    fab!(:membership2) do
      Fabricate(:user_chat_channel_membership, user: user2, chat_channel: channel)
    end
    fab!(:membership3) do
      Fabricate(:user_chat_channel_membership, user: user3, chat_channel: channel)
    end
    fab!(:message) do
      Fabricate(:chat_message, chat_channel: channel, user: user1, message: "this is a new message")
    end

    before do
      membership2.update!(
        notification_level: Chat::UserChatChannelMembership::NOTIFICATION_LEVELS[:always],
      )
    end

    it "sends a desktop notification" do
      messages = notification_messages

      expect(messages.first.data).to include(
        {
          username: user1.username,
          notification_type: Notification.types[:chat_message],
          post_url: message.url,
          translated_title:
            I18n.t(
              "discourse_push_notifications.popup.new_chat_message",
              { username: user1.username, channel: channel.title(user2) },
            ),
          tag: Chat::Notifier.push_notification_tag(:message, channel.id),
          excerpt: message.message,
        },
      )
    end

    context "with watched threads" do
      fab!(:chat_message) { Fabricate(:chat_message, chat_channel: channel, user: user1) }
      fab!(:thread) { Fabricate(:chat_thread, channel: channel, original_message: chat_message) }
      fab!(:thread_message) do
        Fabricate(:chat_message, chat_channel: channel, thread: thread, user: user2)
      end

      before { channel.update!(threading_enabled: true) }

      context "when reading the channel and thread independently" do
        fab!(:subscription) { Fabricate(:bound_push_subscription, user: user1) }
        let(:thread_membership) { thread.membership_for(user1) }
        let(:later_message) { Fabricate(:chat_message, chat_channel: channel, user: user2) }

        before do
          membership1.update!(notification_level: :always)
          thread_membership.update!(notification_level: :watching)
        end

        def notify
          MessageBus.track_publish("/chat/notification-alert/#{user1.id}") do
            described_class.new.execute(
              chat_message_id: thread_message.id,
              except_user_ids: [user2.id],
            )
          end
        end

        def watched_notifications
          user1.notifications.where(notification_type: Notification.types[:chat_watched_thread])
        end

        it "notifies about an unread reply after the recipient reads a newer channel message" do
          membership1.mark_read!(later_message.id)

          expect(notify.size).to eq(1)
          expect(watched_notifications.count).to eq(1)
          expect(
            Jobs::DeliverPushNotification.jobs.sole["args"].first["payload"]["chat_message_id"],
          ).to eq(thread_message.id)
        end

        it "skips an already read thread reply even when the channel is unread" do
          thread_membership.mark_read!(thread_message.id)

          expect(notify).to be_empty
          expect(watched_notifications).to be_empty
          expect(Jobs::DeliverPushNotification.jobs).to be_empty
        end

        it "uses the thread marker for tracked replies without creating a watched notification" do
          thread_membership.update!(notification_level: :tracking)
          membership1.mark_read!(later_message.id)

          expect(notify.size).to eq(1)
          expect(watched_notifications).to be_empty
        end

        it "keeps watched notifications separate from the channel push preference" do
          membership1.update!(notification_level: :never)
          membership1.mark_read!(later_message.id)

          expect(notify).to be_empty
          expect(watched_notifications.count).to eq(1)
          expect(Jobs::DeliverPushNotification.jobs).to be_empty
        end

        it "uses the channel marker for a broadcast even when the thread is unread" do
          thread_message.update!(broadcasted: true)
          membership1.mark_read!(thread_message.id)

          expect(notify).to be_empty
          expect(Jobs::DeliverPushNotification.jobs).to be_empty
        end

        it "uses the channel marker for inline replies when threading is disabled" do
          channel.update!(threading_enabled: false)
          thread_membership.mark_read!(thread_message.id)

          expect(notify.size).to eq(1)
          expect(watched_notifications).to be_empty
        end

        it "falls back to the channel marker without a thread membership" do
          thread_membership.destroy!
          membership1.mark_read!(later_message.id)

          expect(notify).to be_empty
        end

        it "skips muted thread replies but still delivers a broadcast to the channel" do
          thread_membership.update!(notification_level: :muted)
          expect(notify).to be_empty

          thread_message.update!(broadcasted: true)
          expect(notify.size).to eq(1)
        end

        it "skips replies hidden by a deleted original message" do
          chat_message.trash!

          expect(notify).to be_empty
          expect(Jobs::DeliverPushNotification.jobs).to be_empty
        end
      end

      context "when channel notification_level is always" do
        before do
          membership1.update!(
            notification_level: Chat::UserChatChannelMembership::NOTIFICATION_LEVELS[:always],
          )
        end

        it "creates a core notification when watching the thread" do
          thread.membership_for(user1).update!(
            notification_level: Chat::NotificationLevels.all[:watching],
          )

          described_class.new.execute(chat_message_id: thread_message.id)
          notification =
            Notification.where(
              user: user1,
              notification_type: Notification.types[:chat_watched_thread],
            ).last

          expect(notification).to be_present
          expect(notification.notification_type).to eq(Notification.types[:chat_watched_thread])
        end

        it "does not create a core notification when not watching the thread" do
          described_class.new.execute(chat_message_id: thread_message.id)
          notification =
            Notification.where(
              user: user1,
              notification_type: Notification.types[:chat_watched_thread],
            ).last

          expect(notification).to be_nil
        end

        it "does not create a core notification when the thread's original message is trashed" do
          thread.membership_for(user1).update!(
            notification_level: Chat::NotificationLevels.all[:watching],
          )
          chat_message.trash!

          expect { described_class.new.execute(chat_message_id: thread_message.id) }.not_to change {
            Notification.where(notification_type: Notification.types[:chat_watched_thread]).count
          }
        end

        it "does not create a core notification when the channel is muted" do
          thread.membership_for(user1).update!(
            notification_level: Chat::NotificationLevels.all[:watching],
          )
          membership1.update!(muted: true)
          described_class.new.execute(chat_message_id: thread_message.id)
          notification =
            Notification.where(
              user: user1,
              notification_type: Notification.types[:chat_watched_thread],
            ).last

          expect(notification).to be_nil
        end
      end

      context "when channel notification_level is never" do
        before do
          membership1.update!(
            notification_level: Chat::UserChatChannelMembership::NOTIFICATION_LEVELS[:never],
          )
          membership2.update!(
            notification_level: Chat::UserChatChannelMembership::NOTIFICATION_LEVELS[:never],
          )
          thread.membership_for(user1).update!(
            notification_level: Chat::NotificationLevels.all[:watching],
          )
        end

        it "creates a core notification for watched threads" do
          expect {
            described_class.new.execute(
              chat_message_id: thread_message.id,
              except_user_ids: except_user_ids,
            )
          }.to change { Notification.count }
        end

        it "does not create a core notification if channel is muted" do
          membership1.update!(muted: true)
          expect {
            described_class.new.execute(
              chat_message_id: thread_message.id,
              except_user_ids: except_user_ids,
            )
          }.not_to change { Notification.count }
        end

        it "does not create a desktop notification" do
          messages =
            MessageBus
              .track_publish do
                described_class.new.execute(
                  chat_message_id: message.id,
                  except_user_ids: except_user_ids,
                )
              end
              .filter do |published_message|
                published_message.channel == "/chat/notification-alert/#{user1.id}"
              end

          expect(messages).to be_empty
        end

        it "does not create a mobile notification" do
          PostAlerter.expects(:push_notification).never
          described_class.new.execute(
            chat_message_id: thread_message.id,
            except_user_ids: except_user_ids,
          )
        end
      end
    end

    context "with chat_notification_translation_args plugin_modifier" do
      let(:modifier_block) do
        Proc.new do |args|
          args[:username] = "Hijacked"
          args
        end
      end

      it "Allows for changes to the translation args" do
        plugin_instance = Plugin::Instance.new
        plugin_instance.register_modifier(:chat_notification_translation_args, &modifier_block)

        messages = notification_messages

        expect(messages.first.data[:translated_title]).to start_with("Hijacked")
      ensure
        DiscoursePluginRegistry.unregister_modifier(
          plugin_instance,
          :chat_notification_translation_args,
          &modifier_block
        )
      end
    end

    context "with push_notification_filter registered to block push notifications" do
      let!(:original_filters) { DiscoursePluginRegistry._raw_push_notification_filters.dup }

      after { DiscoursePluginRegistry._raw_push_notification_filters.replace(original_filters) }

      it "doesn't send notification alert via MessageBus" do
        Plugin::Instance.new.register_push_notification_filter { |user, payload| false }

        expect(notification_messages).to be_empty
      end
    end

    context "when the channel is muted via membership preferences" do
      before { membership2.update!(muted: true) }

      it "does not send a desktop or mobile notification" do
        PostAlerter.expects(:push_notification).never
        messages = notification_messages
        expect(messages).to be_empty
      end
    end

    context "when notification_level is always" do
      before do
        membership2.update!(
          notification_level: Chat::UserChatChannelMembership::NOTIFICATION_LEVELS[:always],
        )
      end

      it "sends push notifications and message bus notifications" do
        PostAlerter.expects(:push_notification).with(
          user2,
          has_entries(
            {
              username: user1.username,
              notification_type: Notification.types[:chat_message],
              post_url: message.url,
              translated_title:
                I18n.t(
                  "discourse_push_notifications.popup.new_chat_message",
                  { username: user1.username, channel: channel.title(user2) },
                ),
              tag: Chat::Notifier.push_notification_tag(:message, channel.id),
              excerpt: message.message,
            },
          ),
        )
        messages = notification_messages
        expect(messages.length).to eq(1)
      end

      context "when the channel is muted via membership preferences" do
        before { membership2.update!(muted: true) }

        it "does not send a desktop or mobile notification" do
          PostAlerter.expects(:push_notification).never
          messages = notification_messages
          expect(messages).to be_empty
        end
      end
    end

    context "when the target user cannot chat" do
      before { SiteSetting.chat_allowed_groups = group.id }

      it "does not send a desktop notification" do
        expect(notification_messages.count).to be_zero
      end
    end

    context "when the target user cannot see the chat channel" do
      fab!(:private_category) { Fabricate(:private_category, group: group) }

      before { channel.update!(chatable: private_category) }

      it "does not send a desktop notification" do
        expect(notification_messages.count).to be_zero
      end
    end

    context "when the target user has seen the message already" do
      before { membership2.update!(last_read_message_id: message.id) }

      it "does not send a desktop notification" do
        expect(notification_messages.count).to be_zero
      end
    end

    context "when the target user is suspended" do
      before { user2.update!(suspended_till: 1.year.from_now) }

      it "does not send a desktop notification" do
        expect(notification_messages.count).to be_zero
      end
    end

    context "when the target user is inside the except_user_ids array" do
      let(:except_user_ids) { [user2.id] }

      it "does not send a desktop notification" do
        expect(notification_messages.count).to be_zero
      end
    end

    context "when the target user is ignoring the message creator" do
      before { Fabricate(:ignored_user, user: user2, ignored_user: user1) }

      it "does not send a desktop or mobile notification" do
        PostAlerter.expects(:push_notification).never
        expect(notification_messages).to be_empty
      end

      it "does not create a watched thread notification" do
        channel.update!(threading_enabled: true)
        thread = Fabricate(:chat_thread, channel: channel, original_message: message)
        thread_message =
          Fabricate(:chat_message, chat_channel: channel, thread: thread, user: user1)
        thread.add(user2)
        thread.membership_for(user2).update!(
          notification_level: Chat::NotificationLevels.all[:watching],
        )

        expect { described_class.new.execute(chat_message_id: thread_message.id) }.not_to change {
          Notification.where(
            user: user2,
            notification_type: Notification.types[:chat_watched_thread],
          ).count
        }
      end
    end

    context "when the target user is muting the message creator" do
      before { Fabricate(:muted_user, user: user2, muted_user: user1) }

      it "does not send a desktop or mobile notification" do
        PostAlerter.expects(:push_notification).never
        expect(notification_messages).to be_empty
      end
    end

    context "when the target user is ignoring a staff message creator" do
      before do
        user1.update!(admin: true)
        Fabricate(:ignored_user, user: user2, ignored_user: user1)
      end

      it "still sends a desktop notification" do
        expect(notification_messages.count).to eq(1)
      end
    end

    context "when the target user disallows PMs" do
      before { user2.user_option.update!(allow_private_messages: false) }

      it "still sends a desktop notification" do
        expect(notification_messages.count).to eq(1)
      end
    end
  end

  context "for a direct message channel" do
    fab!(:channel) do
      Fabricate(:direct_message_channel, users: [user1, user2], with_membership: false)
    end
    fab!(:membership1) do
      Fabricate(:user_chat_channel_membership, user: user1, chat_channel: channel)
    end
    fab!(:membership2) do
      Fabricate(:user_chat_channel_membership, user: user2, chat_channel: channel)
    end
    fab!(:message) { Fabricate(:chat_message, chat_channel: channel, user: user1) }

    context "when the channel is a group DM" do
      fab!(:membership3) do
        Fabricate(:user_chat_channel_membership, user: user3, chat_channel: channel)
      end

      before do
        channel.add(user3)
        channel.chatable.update!(group: true)
        membership2.update!(
          notification_level: Chat::UserChatChannelMembership::NOTIFICATION_LEVELS[:always],
        )
      end

      it "sends a desktop notification" do
        messages = notification_messages

        expect(messages.first.data).to include(
          {
            username: user1.username,
            notification_type: Notification.types[:chat_message],
            post_url: message.url,
            translated_title:
              I18n.t(
                "discourse_push_notifications.popup.new_chat_message",
                { username: user1.username, channel: channel.title(user2) },
              ),
            tag: Chat::Notifier.push_notification_tag(:message, channel.id),
            excerpt: message.push_notification_excerpt,
          },
        )
      end
    end

    context "when the channel is a regular DM" do
      before do
        membership2.update!(
          notification_level: Chat::UserChatChannelMembership::NOTIFICATION_LEVELS[:always],
        )
      end

      it "sends a desktop notification" do
        messages = notification_messages

        expect(messages.first.data).to include(
          {
            username: user1.username,
            notification_type: Notification.types[:chat_message],
            post_url: message.url,
            translated_title:
              I18n.t(
                "discourse_push_notifications.popup.new_direct_chat_message",
                { username: user1.username },
              ),
            tag: Chat::Notifier.push_notification_tag(:message, channel.id),
            excerpt: message.push_notification_excerpt,
          },
        )
      end
    end

    context "when the channel is muted via membership preferences" do
      before { membership2.update!(muted: true) }

      it "does not send a desktop or mobile notification" do
        PostAlerter.expects(:push_notification).never
        messages = notification_messages
        expect(messages).to be_empty
      end
    end

    context "when notification_level is always" do
      before do
        membership2.update!(
          notification_level: Chat::UserChatChannelMembership::NOTIFICATION_LEVELS[:always],
        )
      end

      it "sends both push notifications and message bus notifications" do
        PostAlerter.expects(:push_notification).with(
          user2,
          has_entries(
            {
              username: user1.username,
              notification_type: Notification.types[:chat_message],
              post_url: message.url,
              translated_title:
                I18n.t(
                  "discourse_push_notifications.popup.new_direct_chat_message",
                  { username: user1.username, channel: channel.title(user2) },
                ),
              tag: Chat::Notifier.push_notification_tag(:message, channel.id),
              excerpt: message.push_notification_excerpt,
            },
          ),
        )
        messages = notification_messages
        expect(messages.length).to eq(1)
      end

      context "when the channel is muted via membership preferences" do
        before { membership2.update!(muted: true) }

        it "does not send a desktop or mobile notification" do
          PostAlerter.expects(:push_notification).never
          messages = notification_messages
          expect(messages).to be_empty
        end
      end
    end

    context "when the target user cannot chat" do
      before { SiteSetting.chat_allowed_groups = group.id }

      it "does not send a desktop notification" do
        expect(notification_messages.count).to be_zero
      end
    end

    context "when the target user cannot see the chat channel" do
      before { membership2.destroy! }

      it "does not send a desktop notification" do
        expect(notification_messages.count).to be_zero
      end
    end

    context "when the target user has seen the message already" do
      before { membership2.update!(last_read_message_id: message.id) }

      it "does not send a desktop notification" do
        expect(notification_messages.count).to be_zero
      end
    end

    context "when the target user is suspended" do
      before { user2.update!(suspended_till: 1.year.from_now) }

      it "does not send a desktop notification" do
        expect(notification_messages.count).to be_zero
      end
    end

    context "when the target user is inside the except_user_ids array" do
      let(:except_user_ids) { [user2.id] }

      it "does not send a desktop notification" do
        expect(notification_messages.count).to be_zero
      end
    end

    context "when the target user is preventing communication from the message creator" do
      before { UserCommScreener.any_instance.expects(:allowing_actor_communication).returns([]) }

      it "does not send a desktop notification" do
        expect(notification_messages.count).to be_zero
      end
    end
  end
end
