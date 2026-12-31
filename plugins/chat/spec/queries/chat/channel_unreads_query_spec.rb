# frozen_string_literal: true

describe Chat::ChannelUnreadsQuery do
  subject(:query) do
    described_class.call(
      channel_ids: channel_ids,
      user: current_user,
      include_missing_memberships: include_missing_memberships,
      include_read: include_read,
    ).map(&:to_h)
  end

  fab!(:channel_1, :category_channel)
  fab!(:current_user, :user)
  let(:include_missing_memberships) { false }
  let(:include_read) { true }
  let(:channel_ids) { [channel_1.id] }

  before do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    channel_1.add(current_user)
  end

  def counts_for(user)
    described_class.call(channel_ids: channel_ids, user: user).first
  end

  context "with unread message" do
    before { Fabricate(:chat_message, chat_channel: channel_1) }

    it "returns a correct unread count" do
      expect(query.first).to eq(
        {
          mention_count: 0,
          unread_count: 1,
          channel_id: channel_1.id,
          watched_threads_unread_count: 0,
        },
      )
    end

    context "when the membership has been muted" do
      before do
        channel_1
          .user_chat_channel_memberships
          .find_by(user_id: current_user.id)
          .update!(muted: true)
      end

      it "returns a zeroed unread count" do
        expect(query.first).to eq(
          {
            mention_count: 0,
            unread_count: 0,
            channel_id: channel_1.id,
            watched_threads_unread_count: 0,
          },
        )
      end
    end

    context "for unread messages in a thread" do
      fab!(:thread_om) { Fabricate(:chat_message, chat_channel: channel_1) }
      fab!(:thread) { Fabricate(:chat_thread, channel: channel_1, original_message: thread_om) }

      it "does include the original message in the unread count" do
        expect(query.first).to eq(
          {
            mention_count: 0,
            unread_count: 2,
            watched_threads_unread_count: 0,
            channel_id: channel_1.id,
          },
        )
      end

      it "does include thread replies in the unread count, as they render inline" do
        Fabricate(:chat_message, chat_channel: channel_1, thread: thread)
        Fabricate(:chat_message, chat_channel: channel_1, thread: thread)
        expect(query.first).to eq(
          {
            mention_count: 0,
            unread_count: 4,
            watched_threads_unread_count: 0,
            channel_id: channel_1.id,
          },
        )
      end

      it "counts a broadcasted reply only once while threading is disabled" do
        Fabricate(:chat_message, chat_channel: channel_1, thread: thread, broadcasted: true)
        expect(query.first).to eq(
          {
            mention_count: 0,
            unread_count: 3,
            watched_threads_unread_count: 0,
            channel_id: channel_1.id,
          },
        )
      end

      context "when threading is enabled" do
        before { channel_1.update!(threading_enabled: true) }

        it "does not include thread replies in the unread count" do
          Fabricate(:chat_message, chat_channel: channel_1, thread: thread)
          Fabricate(:chat_message, chat_channel: channel_1, thread: thread)
          expect(query.first).to eq(
            {
              mention_count: 0,
              unread_count: 2,
              watched_threads_unread_count: 0,
              channel_id: channel_1.id,
            },
          )
        end

        it "includes broadcasted thread replies in the unread count" do
          Fabricate(:chat_message, chat_channel: channel_1, thread: thread)
          Fabricate(:chat_message, chat_channel: channel_1, thread: thread, broadcasted: true)
          expect(query.first).to eq(
            {
              mention_count: 0,
              unread_count: 3,
              watched_threads_unread_count: 0,
              channel_id: channel_1.id,
            },
          )
        end
      end
    end

    context "for multiple channels" do
      fab!(:channel_2, :category_channel)
      let(:channel_ids) { [channel_1.id, channel_2.id] }

      before do
        channel_2.add(current_user)
        Fabricate(:chat_message, chat_channel: channel_2)
        Fabricate(:chat_message, chat_channel: channel_2)
      end

      it "returns accurate counts" do
        expect(query).to match_array(
          [
            {
              mention_count: 0,
              unread_count: 1,
              watched_threads_unread_count: 0,
              channel_id: channel_1.id,
            },
            {
              mention_count: 0,
              unread_count: 2,
              watched_threads_unread_count: 0,
              channel_id: channel_2.id,
            },
          ],
        )
      end

      context "for channels where the user has no membership" do
        before do
          current_user
            .user_chat_channel_memberships
            .where(chat_channel_id: channel_2.id)
            .destroy_all
        end

        it "does not return counts for the channels" do
          expect(query).to match_array(
            [
              {
                mention_count: 0,
                unread_count: 1,
                watched_threads_unread_count: 0,
                channel_id: channel_1.id,
              },
            ],
          )
        end

        context "when include_missing_memberships is true" do
          let(:include_missing_memberships) { true }

          it "does return zeroed counts for the channels" do
            expect(query).to match_array(
              [
                {
                  mention_count: 0,
                  unread_count: 1,
                  watched_threads_unread_count: 0,
                  channel_id: channel_1.id,
                },
                {
                  mention_count: 0,
                  unread_count: 0,
                  watched_threads_unread_count: 0,
                  channel_id: channel_2.id,
                },
              ],
            )
          end

          context "when include_read is false" do
            let(:include_read) { false }

            it "does not return counts for the channels" do
              expect(query).to match_array(
                [
                  {
                    mention_count: 0,
                    unread_count: 1,
                    watched_threads_unread_count: 0,
                    channel_id: channel_1.id,
                  },
                ],
              )
            end
          end
        end
      end
    end
  end

  context "with unread mentions" do
    before { Jobs.run_immediately! }

    def create_mention(message, channel)
      notification =
        Notification.create!(
          notification_type: Notification.types[:chat_mention],
          user_id: current_user.id,
          data: { chat_message_id: message.id, chat_channel_id: channel.id }.to_json,
        )
      Chat::UserMention.create!(
        notifications: [notification],
        user: current_user,
        chat_message: message,
      )
    end

    it "returns a correct unread mention" do
      message = Fabricate(:chat_message, chat_channel: channel_1)
      create_mention(message, channel_1)

      expect(query.first).to eq(
        {
          mention_count: 1,
          unread_count: 1,
          watched_threads_unread_count: 0,
          channel_id: channel_1.id,
        },
      )
    end

    context "for unread mentions in a thread" do
      fab!(:thread_om) { Fabricate(:chat_message, chat_channel: channel_1, user: current_user) }
      fab!(:thread) { Fabricate(:chat_thread, channel: channel_1, original_message: thread_om) }

      it "does include the original message in the mention count" do
        create_mention(thread_om, channel_1)
        expect(query.first).to eq(
          {
            mention_count: 1,
            unread_count: 1,
            watched_threads_unread_count: 0,
            channel_id: channel_1.id,
          },
        )
      end

      it "includes thread messages with mentions in the channel mention count" do
        thread_message_1 = Fabricate(:chat_message, chat_channel: channel_1, thread: thread)
        thread_message_2 = Fabricate(:chat_message, chat_channel: channel_1, thread: thread)
        create_mention(thread_message_1, channel_1)
        create_mention(thread_message_2, channel_1)

        # Channel has threading disabled (default), so the thread replies render
        # inline and count toward unread_count alongside the OM.
        expect(query.first).to eq(
          {
            mention_count: 2,
            unread_count: 3,
            watched_threads_unread_count: 0,
            channel_id: channel_1.id,
          },
        )
      end

      it "excludes thread mentions when the thread original message is deleted" do
        channel_1.update!(threading_enabled: true)
        thread.add(current_user)
        reply = Fabricate(:chat_message, chat_channel: channel_1, thread: thread)
        create_mention(reply, channel_1)
        thread_om.trash!

        expect(query.first).to eq(
          {
            mention_count: 0,
            unread_count: 0,
            watched_threads_unread_count: 0,
            channel_id: channel_1.id,
          },
        )
      end
    end

    context "for unread mentions in a thread the user does not participate in" do
      fab!(:thread_om) { Fabricate(:chat_message, chat_channel: channel_1) }
      fab!(:thread) { Fabricate(:chat_thread, channel: channel_1, original_message: thread_om) }

      it "counts a mention in a reply that renders inline" do
        reply = Fabricate(:chat_message, chat_channel: channel_1, thread: thread)
        create_mention(reply, channel_1)

        expect(thread.membership_for(current_user)).to be_nil
        expect(query.first).to eq(
          {
            mention_count: 1,
            unread_count: 2,
            watched_threads_unread_count: 0,
            channel_id: channel_1.id,
          },
        )
      end

      context "when threading is enabled" do
        before { channel_1.update!(threading_enabled: true) }

        it "does not count the mention at the channel level, as the reply lives in a thread" do
          reply = Fabricate(:chat_message, chat_channel: channel_1, thread: thread)
          create_mention(reply, channel_1)

          expect(query.first).to eq(
            {
              mention_count: 0,
              unread_count: 1,
              watched_threads_unread_count: 0,
              channel_id: channel_1.id,
            },
          )
        end
      end
    end

    context "for multiple channels" do
      fab!(:channel_2, :category_channel)
      let(:channel_ids) { [channel_1.id, channel_2.id] }

      it "returns accurate counts" do
        message = Fabricate(:chat_message, chat_channel: channel_1)
        create_mention(message, channel_1)

        channel_2.add(current_user)
        Fabricate(:chat_message, chat_channel: channel_2)
        message_2 = Fabricate(:chat_message, chat_channel: channel_2)
        create_mention(message_2, channel_2)

        expect(query).to match_array(
          [
            {
              mention_count: 1,
              unread_count: 1,
              watched_threads_unread_count: 0,
              channel_id: channel_1.id,
            },
            {
              mention_count: 1,
              unread_count: 2,
              watched_threads_unread_count: 0,
              channel_id: channel_2.id,
            },
          ],
        )
      end

      it "aggregates multiple unread mentions per channel while excluding read and unlisted channels" do
        message_1 = Fabricate(:chat_message, chat_channel: channel_1)
        message_2 = Fabricate(:chat_message, chat_channel: channel_1)
        create_mention(message_1, channel_1)
        create_mention(message_2, channel_1)

        channel_2.add(current_user)
        read_message = Fabricate(:chat_message, chat_channel: channel_2)
        create_mention(read_message, channel_2)
        channel_2.membership_for(current_user).mark_read!(read_message.id)

        excluded_channel = Fabricate(:category_channel)
        excluded_channel.add(current_user)
        excluded_message = Fabricate(:chat_message, chat_channel: excluded_channel)
        create_mention(excluded_message, excluded_channel)

        expect(query).to match_array(
          [
            {
              mention_count: 2,
              unread_count: 2,
              watched_threads_unread_count: 0,
              channel_id: channel_1.id,
            },
            {
              mention_count: 0,
              unread_count: 0,
              watched_threads_unread_count: 0,
              channel_id: channel_2.id,
            },
          ],
        )
      end

      it "returns muted channels with unread mentions when include_read is false" do
        message = Fabricate(:chat_message, chat_channel: channel_1)
        create_mention(message, channel_1)
        channel_1.membership_for(current_user).update!(muted: true)

        channel_2.add(current_user)

        result =
          described_class.call(
            channel_ids: channel_ids,
            user: current_user,
            include_read: false,
          ).map(&:to_h)

        expect(result).to eq(
          [
            {
              mention_count: 1,
              unread_count: 0,
              watched_threads_unread_count: 0,
              channel_id: channel_1.id,
            },
          ],
        )
      end

      it "ignores unread mentions in unlisted channels when user has no membership in requested channels" do
        unlisted_channel = Fabricate(:category_channel)
        unlisted_channel.add(current_user)
        unlisted_message = Fabricate(:chat_message, chat_channel: unlisted_channel)
        create_mention(unlisted_message, unlisted_channel)

        unjoined_channel = Fabricate(:category_channel)

        expect(
          described_class.call(channel_ids: [unjoined_channel.id], user: current_user),
        ).to be_empty

        expect(
          described_class.call(
            channel_ids: [unjoined_channel.id],
            user: current_user,
            include_missing_memberships: true,
          ).map(&:to_h),
        ).to eq(
          [
            {
              channel_id: unjoined_channel.id,
              unread_count: 0,
              mention_count: 0,
              watched_threads_unread_count: 0,
            },
          ],
        )
      end
    end
  end

  context "with watched threads" do
    fab!(:message) { Fabricate(:chat_message, chat_channel: channel_1, user: current_user) }
    fab!(:thread) { Fabricate(:chat_thread, channel: channel_1, original_message: message) }
    fab!(:thread_reply) { Fabricate(:chat_message, chat_channel: channel_1, thread: thread) }

    before do
      channel_1.update(threading_enabled: true)
      channel_1.membership_for(current_user).mark_read!(message.id)
      thread.membership_for(current_user).update!(
        notification_level: ::Chat::NotificationLevels.all[:watching],
      )
    end

    it "returns correct watched thread unread count" do
      expect(query.first).to eq(
        {
          mention_count: 0,
          unread_count: 0,
          watched_threads_unread_count: 1,
          channel_id: channel_1.id,
        },
      )
    end

    it "returns unread and watched thread unread counts" do
      Fabricate(:chat_message, chat_channel: channel_1)
      expect(query.first).to eq(
        {
          mention_count: 0,
          unread_count: 1,
          watched_threads_unread_count: 1,
          channel_id: channel_1.id,
        },
      )
    end

    context "when the thread's original message has been deleted" do
      before { message.update!(deleted_at: 1.minute.ago) }

      it "does not count replies in the thread" do
        expect(query.first).to eq(
          {
            mention_count: 0,
            unread_count: 0,
            watched_threads_unread_count: 0,
            channel_id: channel_1.id,
          },
        )
      end
    end

    context "when the thread is forced and its original message has been deleted" do
      before do
        channel_1.update!(threading_enabled: false)
        thread.update!(force: true)
        message.update!(deleted_at: 1.minute.ago)
      end

      it "does not count replies in the thread" do
        expect(query.first).to eq(
          {
            mention_count: 0,
            unread_count: 0,
            watched_threads_unread_count: 0,
            channel_id: channel_1.id,
          },
        )
      end
    end

    context "for multiple channels" do
      fab!(:channel_2, :category_channel)
      fab!(:message_2) { Fabricate(:chat_message, chat_channel: channel_2, user: current_user) }
      fab!(:thread_2) { Fabricate(:chat_thread, channel: channel_2, original_message: message_2) }
      let(:channel_ids) { [channel_1.id, channel_2.id] }

      before do
        channel_2.add(current_user)
        channel_2.update(threading_enabled: true)
        channel_2.membership_for(current_user).mark_read!(message_2.id)
        thread_2.membership_for(current_user).update!(
          notification_level: ::Chat::NotificationLevels.all[:watching],
        )

        Fabricate(:chat_message, chat_channel: channel_2, thread: thread_2)
        Fabricate(:chat_message, chat_channel: channel_2, thread: thread_2)
      end

      it "returns accurate counts" do
        expect(query).to match_array(
          [
            {
              mention_count: 0,
              unread_count: 0,
              watched_threads_unread_count: 1,
              channel_id: channel_1.id,
            },
            {
              mention_count: 0,
              unread_count: 0,
              watched_threads_unread_count: 2,
              channel_id: channel_2.id,
            },
          ],
        )
      end
    end
  end

  context "with nothing unread" do
    it "returns a correct state" do
      expect(query.first).to eq(
        {
          mention_count: 0,
          unread_count: 0,
          watched_threads_unread_count: 0,
          channel_id: channel_1.id,
        },
      )
    end

    context "when include_read is false" do
      let(:include_read) { false }

      it "returns nothing" do
        expect(query).to eq([])
      end
    end
  end

  context "with direct message channel and reply messages" do
    fab!(:other_user, :user)
    fab!(:dm_channel) { Fabricate(:direct_message_channel, users: [current_user, other_user]) }
    let(:channel_ids) { [dm_channel.id] }

    it "counts reply messages in DM threads as unread_count" do
      first_message = Fabricate(:chat_message, chat_channel: dm_channel, user: other_user)
      dm_channel.membership_for(current_user).mark_read!(first_message.id)

      Chat::CreateMessage.call(
        guardian: Guardian.new(other_user),
        params: {
          chat_channel_id: dm_channel.id,
          message: "This is a reply",
          in_reply_to_id: first_message.id,
        },
      )

      expect(query.first).to eq(
        mention_count: 0,
        unread_count: 1,
        watched_threads_unread_count: 0,
        channel_id: dm_channel.id,
      )
    end

    it "does not count sender's own reply as unread" do
      first_message = Fabricate(:chat_message, chat_channel: dm_channel, user: other_user)
      dm_channel.membership_for(current_user).mark_read!(first_message.id)

      Chat::CreateMessage.call(
        guardian: Guardian.new(current_user),
        params: {
          chat_channel_id: dm_channel.id,
          message: "This is my reply",
          in_reply_to_id: first_message.id,
        },
      )

      expect(query.first).to eq(
        mention_count: 0,
        unread_count: 0,
        watched_threads_unread_count: 0,
        channel_id: dm_channel.id,
      )
    end

    it "does not count SDK-forced thread replies at the channel level" do
      first_message = Fabricate(:chat_message, chat_channel: dm_channel, user: other_user)
      dm_channel.membership_for(current_user).mark_read!(first_message.id)

      Chat::CreateMessage.call(
        guardian: Guardian.new(other_user),
        options: {
          force_thread: true,
        },
        params: {
          chat_channel_id: dm_channel.id,
          message: "This is a forced thread reply",
          in_reply_to_id: first_message.id,
        },
      )

      expect(query.first).to eq(
        mention_count: 0,
        unread_count: 0,
        watched_threads_unread_count: 0,
        channel_id: dm_channel.id,
      )
    end
  end

  context "with category channel and reply messages (threading disabled)" do
    fab!(:other_user, :user)
    fab!(:bystander, :user)
    fab!(:first_message) { Fabricate(:chat_message, chat_channel: channel_1, user: current_user) }

    before do
      channel_1.add(other_user)
      channel_1.add(bystander)
      [current_user, other_user, bystander].each do |user|
        channel_1.membership_for(user).mark_read!(first_message.id)
      end
    end

    def reply(user: other_user, force_thread: false)
      Chat::CreateMessage.call(
        guardian: Guardian.new(user),
        options: {
          force_thread: force_thread,
        },
        params: {
          chat_channel_id: channel_1.id,
          message: "This is a reply",
          in_reply_to_id: first_message.id,
        },
      ).message_instance
    end

    it "counts replies to the user's message as unread" do
      reply

      expect(query.first).to eq(
        mention_count: 0,
        unread_count: 1,
        watched_threads_unread_count: 0,
        channel_id: channel_1.id,
      )
    end

    it "counts the reply for channel members who are not in the thread" do
      reply
      expect(counts_for(bystander).unread_count).to eq(1)
    end

    it "does not count the sender's own reply as unread" do
      reply(user: current_user)

      expect(query.first).to eq(
        mention_count: 0,
        unread_count: 0,
        watched_threads_unread_count: 0,
        channel_id: channel_1.id,
      )
    end

    it "does not count SDK-forced thread replies at the channel level" do
      reply(force_thread: true)

      expect(query.first).to eq(
        mention_count: 0,
        unread_count: 0,
        watched_threads_unread_count: 0,
        channel_id: channel_1.id,
      )
    end

    it "stops counting the reply once the channel has been read" do
      reply_message = reply

      expect(query.first[:unread_count]).to eq(1)

      Chat::UpdateUserChannelLastRead.call(
        guardian: Guardian.new(current_user),
        params: {
          channel_id: channel_1.id,
          message_id: reply_message.id,
        },
      )

      expect(counts_for(current_user).unread_count).to eq(0)
    end
  end

  context "when a broadcasted thread reply belongs to a trashed thread" do
    fab!(:other_user, :user)

    before { channel_1.update!(threading_enabled: true) }

    it "does not count the hidden broadcasted reply in unread_count" do
      original = Fabricate(:chat_message, chat_channel: channel_1, user: other_user)
      channel_1.membership_for(current_user).mark_read!(original.id)
      thread = Fabricate(:chat_thread, channel: channel_1, original_message: original)
      Fabricate(
        :chat_message,
        chat_channel: channel_1,
        thread: thread,
        user: other_user,
        broadcasted: true,
      )
      original.trash!

      expect(
        described_class.call(channel_ids: [channel_1.id], user: current_user).first.unread_count,
      ).to eq(0)
    end
  end
end
