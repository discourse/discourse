# frozen_string_literal: true

describe Chat::Publisher do
  fab!(:channel, :category_channel)
  fab!(:message_1) { Fabricate(:chat_message, chat_channel: channel) }

  describe ".publish_delete!" do
    fab!(:message_2) { Fabricate(:chat_message, chat_channel: channel) }
    before { message_2.trash! }

    it "publishes the correct data" do
      data =
        MessageBus.track_publish { described_class.publish_delete!(channel, message_2) }[0].data

      expect(data["deleted_at"]).to eq(message_2.deleted_at.iso8601(3))
      expect(data["deleted_by_id"]).to eq(message_2.deleted_by_id)
      expect(data["deleted_id"]).to eq(message_2.id)
      expect(data["latest_not_deleted_message_id"]).to eq(message_1.id)
      expect(data["type"]).to eq("delete")
    end

    context "when there are no earlier messages in the channel to send as latest_not_deleted_message_id" do
      it "publishes nil" do
        data =
          MessageBus.track_publish { described_class.publish_delete!(channel, message_1) }[0].data

        expect(data["latest_not_deleted_message_id"]).to eq(nil)
      end
    end

    context "when the message is a broadcasted thread reply" do
      fab!(:thread) { Fabricate(:chat_thread, channel: channel) }

      before do
        channel.update!(threading_enabled: true)
        message_1.update!(thread: thread)
        message_2.update!(thread: thread, broadcasted: true)
      end

      it "publishes deletes to both the thread bus and the channel bus" do
        publishes = MessageBus.track_publish { described_class.publish_delete!(channel, message_2) }

        thread_publish =
          publishes.find { |p| p.channel == "/chat/#{channel.id}/thread/#{thread.id}" }
        channel_publish = publishes.find { |p| p.channel == "/chat/#{channel.id}" }

        expect(thread_publish.data["type"]).to eq("delete")
        expect(channel_publish.data["type"]).to eq("delete")
      end

      context "when threading is disabled after the broadcast" do
        before { channel.update!(threading_enabled: false) }

        it "publishes the delete without touching the thread bus" do
          publishes =
            MessageBus.track_publish { described_class.publish_delete!(channel, message_2) }
          channels = publishes.map(&:channel)

          expect(channels).to include("/chat/#{channel.id}")
          expect(channels).not_to include("/chat/#{channel.id}/thread/#{thread.id}")
        end
      end
    end

    context "when the message is in a thread and the channel has threading_enabled" do
      before do
        thread = Fabricate(:chat_thread, channel: channel)
        message_1.update!(thread: thread)
        message_2.update!(thread: thread)
        channel.update!(threading_enabled: true)
      end

      it "publishes the correct latest not deleted message id" do
        data =
          MessageBus.track_publish { described_class.publish_delete!(channel, message_2) }[0].data

        expect(data["deleted_at"]).to eq(message_2.deleted_at.iso8601(3))
        expect(data["deleted_id"]).to eq(message_2.id)
        expect(data["latest_not_deleted_message_id"]).to eq(message_1.id)
        expect(data["type"]).to eq("delete")
      end
    end
  end

  describe ".publish_refresh!" do
    it "publishes the message" do
      data =
        MessageBus.track_publish { described_class.publish_refresh!(channel, message_1) }[0].data

      expect(data["chat_message"]["id"]).to eq(message_1.id)
      expect(data["type"]).to eq("refresh")
    end
  end

  describe ".publish_user_tracking_state!" do
    fab!(:channel, :category_channel)
    fab!(:message_1) { Fabricate(:chat_message, chat_channel: channel) }
    fab!(:user)

    let(:data) do
      MessageBus
        .track_publish { described_class.publish_user_tracking_state!(user, channel, message_1) }
        .first
        .data
    end

    context "when the user has channel membership" do
      fab!(:membership) do
        Fabricate(:user_chat_channel_membership, chat_channel: channel, user: user)
      end

      it "publishes the tracking state with correct counts" do
        expect(data["unread_count"]).to eq(1)
        expect(data["mention_count"]).to eq(0)
      end
    end

    context "when the user has no channel membership" do
      it "publishes the tracking state with zeroed out counts" do
        expect(data["channel_id"]).to eq(channel.id)
        expect(data["last_read_message_id"]).to eq(message_1.id)
        expect(data["thread_id"]).to eq(nil)
        expect(data["unread_count"]).to eq(0)
        expect(data["mention_count"]).to eq(0)
      end
    end

    context "when the channel has threading enabled and the message is a thread reply" do
      fab!(:thread) { Fabricate(:chat_thread, channel: channel) }

      before do
        message_1.update!(thread: thread)
        thread.update_last_message_id!
        channel.update!(threading_enabled: true)
      end

      context "when the user has thread membership" do
        fab!(:membership) { Fabricate(:user_chat_thread_membership, thread: thread, user: user) }

        it "publishes the tracking state with correct counts" do
          expect(data["thread_id"]).to eq(thread.id)
          expect(data["unread_thread_overview"]).to eq(
            { thread.id.to_s => thread.reload.last_message.created_at.iso8601(3) },
          )
          expect(data["thread_tracking"]).to eq(
            {
              "unread_count" => 1,
              "mention_count" => 0,
              "watched_threads_unread_count" => 0,
              "last_reply_created_at" => nil,
            },
          )
        end
      end

      context "when the user has no thread membership" do
        it "publishes the tracking state with zeroed out counts" do
          expect(data["thread_id"]).to eq(thread.id)
          expect(data["unread_thread_overview"]).to eq({})
          expect(data["thread_tracking"]).to eq(
            {
              "unread_count" => 0,
              "mention_count" => 0,
              "watched_threads_unread_count" => 0,
              "last_reply_created_at" => nil,
            },
          )
        end
      end
    end
  end

  describe ".calculate_publish_targets" do
    context "when threading_enabled is false for the channel" do
      before { channel.update!(threading_enabled: false) }

      context "when the message is the original message of a thread" do
        fab!(:thread) { Fabricate(:chat_thread, original_message: message_1, channel: channel) }

        it "generates the correct targets" do
          targets = described_class.calculate_publish_targets(channel, message_1)
          expect(targets).to contain_exactly("/chat/#{channel.id}")
        end
      end

      context "when the message is a thread reply" do
        fab!(:thread) do
          Fabricate(
            :chat_thread,
            original_message: Fabricate(:chat_message, chat_channel: channel),
            channel: channel,
          )
        end

        before { message_1.update!(thread: thread) }

        it "generates the correct targets" do
          targets = described_class.calculate_publish_targets(channel, message_1)
          expect(targets).to contain_exactly("/chat/#{channel.id}")
        end
      end

      context "when the message is not part of a thread" do
        it "generates the correct targets" do
          targets = described_class.calculate_publish_targets(channel, message_1)
          expect(targets).to contain_exactly("/chat/#{channel.id}")
        end
      end
    end

    context "when threading_enabled is true for the channel" do
      before { channel.update!(threading_enabled: true) }

      context "when the message is the original message of a thread" do
        fab!(:thread) { Fabricate(:chat_thread, original_message: message_1, channel: channel) }

        it "generates the correct targets" do
          targets = described_class.calculate_publish_targets(channel, message_1)
          expect(targets).to contain_exactly(
            "/chat/#{channel.id}",
            "/chat/#{channel.id}/thread/#{thread.id}",
          )
        end
      end

      context "when the message is a thread reply" do
        fab!(:thread) do
          Fabricate(
            :chat_thread,
            original_message: Fabricate(:chat_message, chat_channel: channel),
            channel: channel,
          )
        end

        before { message_1.update!(thread: thread) }

        it "generates the correct targets" do
          targets = described_class.calculate_publish_targets(channel, message_1)
          expect(targets).to contain_exactly("/chat/#{channel.id}/thread/#{thread.id}")
        end
      end

      context "when the message is not part of a thread" do
        it "generates the correct targets" do
          targets = described_class.calculate_publish_targets(channel, message_1)
          expect(targets).to contain_exactly("/chat/#{channel.id}")
        end
      end
    end
  end

  it "does not publish a broadcast reply to the channel when a forced thread is missing its original" do
    channel.update!(threading_enabled: false)
    thread = Fabricate(:chat_thread, channel: channel, force: true)
    message_1.update!(thread: thread, broadcasted: true)
    thread.original_message.delete
    message_1.reload

    events =
      MessageBus.track_publish do
        described_class.publish_new!(channel, message_1, nil)
        described_class.publish_processed!(message_1)
        described_class.publish_edit!(channel, message_1)
        described_class.publish_refresh!(channel, message_1)
        described_class.publish_restore!(channel, message_1)
        described_class.publish_reaction!(channel, message_1, :add, message_1.user, "heart")
      end

    expect(events).to be_empty
  end

  it "delivers a hidden thread update to the category moderator" do
    SiteSetting.enable_category_group_moderation = true
    channel.update!(threading_enabled: true)
    thread = Fabricate(:chat_thread, channel: channel)
    message_1.update!(thread: thread)
    thread.original_message.trash!
    group = Fabricate(:group)
    SiteSetting.chat_allowed_groups = group.id
    group.add(message_1.user)
    channel.chatable.category_moderation_groups.create!(group: group)

    events = MessageBus.track_publish { described_class.publish_edit!(channel, message_1) }

    expect(events.map(&:channel)).to eq(["/chat/#{channel.id}/thread/#{thread.id}"])
    expect(events.first.user_ids).to include(message_1.user_id)

    reaction_events =
      MessageBus.track_publish do
        described_class.publish_reaction!(channel, message_1, :add, message_1.user, "heart")
      end

    expect(reaction_events.map(&:channel)).to eq(["/chat/#{channel.id}/thread/#{thread.id}"])
    expect(reaction_events.first.user_ids).to include(message_1.user_id)
    expect(reaction_events.first.group_ids).to be_nil
  end

  it "limits hidden thread updates in a direct message to participating moderators" do
    participant = Fabricate(:moderator)
    Fabricate(:moderator)
    dm = Fabricate(:direct_message_channel, users: [participant, message_1.user])
    dm.update!(threading_enabled: true)
    thread = Fabricate(:chat_thread, channel: dm)
    reply = Fabricate(:chat_message, chat_channel: dm, thread: thread)
    thread.original_message.trash!

    events = MessageBus.track_publish { described_class.publish_edit!(dm, reply) }

    expect(events.map(&:channel)).to eq(["/chat/#{dm.id}/thread/#{thread.id}"])
    expect(events.first.user_ids).to contain_exactly(participant.id)
  end

  it "rechecks thread original visibility when the original was trashed after loading" do
    moderator = Fabricate(:moderator)
    channel.update!(threading_enabled: true)
    thread = Fabricate(:chat_thread, channel: channel)
    message_1.update!(thread: thread, broadcasted: true)
    message_1.thread.original_message

    Chat::Message.find(thread.original_message_id).trash!(moderator)

    events =
      MessageBus.track_publish do
        described_class.publish_edit!(channel, message_1)
        described_class.publish_new_message_indicator(channel, message_1)
      end

    expect(events.map(&:channel)).to eq(["/chat/#{channel.id}/thread/#{thread.id}"])
    expect(events.first.group_ids).to be_nil
    expect(events.first.user_ids).to include(moderator.id)
    expect(events.first.user_ids).not_to include(message_1.user_id)
  end

  it "routes new replies and reactions using the refreshed channel threading setting" do
    channel.update!(threading_enabled: false)
    thread = Fabricate(:chat_thread, channel: channel)
    message_1.update!(thread: thread)
    message_1.chat_channel
    message_1.thread.channel

    Chat::Channel.find(channel.id).update!(threading_enabled: true)

    new_events = MessageBus.track_publish { described_class.publish_new!(channel, message_1, nil) }
    sent_events = new_events.select { |e| e.data.is_a?(Hash) && e.data["type"] == "sent" }
    indicator_events = new_events.select { |e| e.channel == "/chat/#{channel.id}/new-messages" }

    expect(sent_events.map(&:channel)).to eq(["/chat/#{channel.id}/thread/#{thread.id}"])
    expect(sent_events.first.data["chat_message"]["thread_id"]).to eq(thread.id)
    expect(indicator_events.map { |e| e.data[:type] }).to eq(["thread"])

    reaction_events =
      MessageBus.track_publish do
        described_class.publish_reaction!(channel, message_1, :add, message_1.user, "heart")
      end
    expect(reaction_events.map(&:channel)).to eq(["/chat/#{channel.id}/thread/#{thread.id}"])

    Chat::Channel.find(channel.id).update!(threading_enabled: false)

    edit_events = MessageBus.track_publish { described_class.publish_edit!(channel, message_1) }
    expect(edit_events.map(&:channel)).to eq(["/chat/#{channel.id}"])
    expect(edit_events.first.data["chat_message"]["thread_id"]).to be_nil
  end

  it "skips publication without raising when the channel is trashed before publishing a threaded message" do
    channel.update!(threading_enabled: true)
    thread = Fabricate(:chat_thread, channel: channel)
    message_1.update!(thread: thread)
    message_1.chat_channel
    message_1.thread.channel

    channel.trash!

    events =
      MessageBus.track_publish do
        described_class.publish_edit!(channel, message_1)
        described_class.publish_processed!(message_1)
        described_class.publish_new!(channel, message_1, nil)
      end

    expect(events).to be_empty
  end

  describe ".publish_new!" do
    let(:staged_id) { 999 }

    context "when the message is not a thread reply" do
      it "publishes to the new_messages_message_bus_channel" do
        messages =
          MessageBus.track_publish(described_class.new_messages_message_bus_channel(channel.id)) do
            described_class.publish_new!(channel, message_1, staged_id)
          end
        expect(messages.first.data).to eq(
          {
            type: "channel",
            channel_id: channel.id,
            thread_id: nil,
            message:
              Chat::MessageSerializer
                .new(message_1, { scope: Guardian.new(nil), root: false })
                .as_json
                .merge(created_at: message_1.created_at.iso8601(3)),
          },
        )
      end

      it "restricts MessageBus delivery when anonymous access is disabled" do
        SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:trust_level_1]

        messages =
          MessageBus.track_publish("/chat/#{channel.id}") do
            described_class.publish_new!(channel, message_1, staged_id)
          end

        expect(messages.first.group_ids).to contain_exactly(*Chat.allowed_group_ids)
        expect(messages.first.user_ids).to eq(nil)
      end

      it "publishes restricted category messages to bounded category permission groups" do
        category_group = Fabricate(:group)
        chat_group = Fabricate(:group)
        category = Fabricate(:private_category, group: category_group)
        restricted_channel = Fabricate(:category_channel, chatable: category)
        message = Fabricate(:chat_message, chat_channel: restricted_channel)
        SiteSetting.chat_allowed_groups = chat_group.id

        published_message =
          MessageBus
            .track_publish(described_class.root_message_bus_channel(restricted_channel.id)) do
              described_class.publish_new!(restricted_channel, message, staged_id)
            end
            .first

        expect(published_message.user_ids).to eq(nil)
        expect(published_message.group_ids).to contain_exactly(
          *restricted_channel.allowed_group_ids.map do |group_id|
            "chat-restricted-category-group-#{group_id}"
          end,
        )
      end

      shared_examples "delivering messages to eligible logged in users" do |enabled:|
        it "bounds logged-in category delivery by chat eligibility with granular permissions #{enabled}" do
          SiteSetting.granular_anonymous_and_logged_in_groups_permissions = enabled
          category = Fabricate(:category, permissions: { logged_in_users: :full })
          restricted_channel = Fabricate(:category_channel, chatable: category)
          message = Fabricate(:chat_message, chat_channel: restricted_channel)
          chat_group = Fabricate(:group)
          SiteSetting.chat_allowed_groups = chat_group.id
          user = Fabricate(:user)
          user_group_ids = [
            Group::AUTO_GROUPS[:trust_level_0],
            Group::AUTO_GROUPS[:logged_in_users],
          ]

          published_message =
            MessageBus
              .track_publish(described_class.root_message_bus_channel(restricted_channel.id)) do
                described_class.publish_new!(restricted_channel, message, staged_id)
              end
              .first

          expect(published_message.group_ids).to contain_exactly(
            *Chat::CategoryChannel::STAFF_GROUP_IDS.map do |group_id|
              "chat-restricted-category-group-#{group_id}"
            end,
            "chat-restricted-category-group-#{Group::AUTO_GROUPS[:logged_in_users]}",
          )
          expect(
            MessageBus::Client.new(
              client_id: "chat-disallowed",
              user_id: user.id,
              group_ids: Chat.message_bus_group_ids_for(user_group_ids),
              message_bus: MessageBus,
            ).allowed?(published_message),
          ).to eq(false)
          expect(
            MessageBus::Client.new(
              client_id: "chat-allowed",
              user_id: user.id,
              group_ids: Chat.message_bus_group_ids_for(user_group_ids + [chat_group.id]),
              message_bus: MessageBus,
            ).allowed?(published_message),
          ).to eq(true)
          expect(
            MessageBus::Client.new(client_id: "anonymous", message_bus: MessageBus).allowed?(
              published_message,
            ),
          ).to eq(false)
        end
      end

      context "when granular permissions are disabled" do
        include_examples "delivering messages to eligible logged in users", enabled: false
      end

      context "when granular permissions are enabled" do
        include_examples "delivering messages to eligible logged in users", enabled: true
      end

      it "publishes to trust level 0 when chat is allowed for everyone" do
        SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]

        messages =
          MessageBus.track_publish("/chat/#{channel.id}") do
            described_class.publish_new!(channel, message_1, staged_id)
          end

        expect(messages.first.group_ids).to contain_exactly(
          Group::AUTO_GROUPS[:admins],
          Group::AUTO_GROUPS[:moderators],
          Group::AUTO_GROUPS[:trust_level_0],
        )
        expect(messages.first.user_ids).to eq(nil)
        expect(
          MessageBus::Client.new(client_id: "anonymous", message_bus: MessageBus).allowed?(
            messages.first,
          ),
        ).to eq(false)
        expect(
          MessageBus::Client.new(
            client_id: "allowed",
            group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
            message_bus: MessageBus,
          ).allowed?(messages.first),
        ).to eq(true)
        expect(
          MessageBus::Client.new(
            client_id: "disallowed",
            user_id: 1,
            message_bus: MessageBus,
          ).allowed?(messages.first),
        ).to eq(false)
      end

      it "allows anonymous clients by default" do
        messages =
          MessageBus.track_publish("/chat/#{channel.id}") do
            described_class.publish_new!(channel, message_1, staged_id)
          end

        expect(messages.first.group_ids).to eq(nil)
        expect(messages.first.user_ids).to eq(nil)
        expect(
          MessageBus::Client.new(client_id: "anonymous", message_bus: MessageBus).allowed?(
            messages.first,
          ),
        ).to eq(true)
      end

      it "does not allow anonymous clients when public channels are disabled" do
        SiteSetting.chat_allowed_groups =
          "#{Group::AUTO_GROUPS[:everyone]}|#{Group::AUTO_GROUPS[:anonymous_users]}"
        SiteSetting.enable_public_channels = false

        messages =
          MessageBus.track_publish("/chat/#{channel.id}") do
            described_class.publish_new!(channel, message_1, staged_id)
          end

        expect(
          MessageBus::Client.new(client_id: "anonymous", message_bus: MessageBus).allowed?(
            messages.first,
          ),
        ).to eq(false)
      end

      it "publishes to trust level 0 when everyone is mapped to logged_in_users" do
        SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
        SiteSetting.granular_anonymous_and_logged_in_groups_permissions = true

        messages =
          MessageBus.track_publish("/chat/#{channel.id}") do
            described_class.publish_new!(channel, message_1, staged_id)
          end

        expect(messages.first.group_ids).to contain_exactly(
          Group::AUTO_GROUPS[:admins],
          Group::AUTO_GROUPS[:moderators],
          Group::AUTO_GROUPS[:trust_level_0],
        )
      end
    end

    context "when the message is a thread reply" do
      fab!(:thread) do
        Fabricate(
          :chat_thread,
          original_message: Fabricate(:chat_message, chat_channel: channel),
          channel: channel,
        )
      end

      before { message_1.update!(thread: thread) }

      context "if threading_enabled is false for the channel" do
        before { channel.update!(threading_enabled: false) }

        it "publishes to the new_messages_message_bus_channel" do
          messages =
            MessageBus.track_publish(
              described_class.new_messages_message_bus_channel(channel.id),
            ) { described_class.publish_new!(channel, message_1, staged_id) }
          expect(messages).not_to be_empty
        end

        it "restricts MessageBus delivery when anonymous access is disabled" do
          SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:trust_level_1]

          messages =
            MessageBus.track_publish("/chat/#{channel.id}") do
              described_class.publish_new!(channel, message_1, staged_id)
            end

          expect(messages.first.group_ids).to contain_exactly(*Chat.allowed_group_ids)
          expect(messages.first.user_ids).to eq(nil)
        end
      end

      context "if threading_enabled is true for the channel" do
        before { channel.update!(threading_enabled: true) }

        it "does publish to the new_messages_message_bus_channel" do
          messages =
            MessageBus.track_publish(
              described_class.new_messages_message_bus_channel(channel.id),
            ) { described_class.publish_new!(channel, message_1, staged_id) }
          expect(messages.first.data).to eq(
            {
              type: "thread",
              channel_id: channel.id,
              thread_id: thread.id,
              force_thread: false,
              message:
                Chat::MessageSerializer
                  .new(message_1, { scope: Guardian.new(nil), root: false })
                  .as_json
                  .merge(created_at: message_1.created_at.iso8601(3)),
            },
          )
        end

        it "restricts MessageBus delivery when anonymous access is disabled" do
          SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:trust_level_1]

          messages =
            MessageBus.track_publish("/chat/#{channel.id}") do
              described_class.publish_new!(channel, message_1, staged_id)
            end

          expect(messages.first.group_ids).to contain_exactly(*Chat.allowed_group_ids)
          expect(messages.first.user_ids).to eq(nil)
        end
      end
    end
  end
end
