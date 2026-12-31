# frozen_string_literal: true

RSpec.describe Chat::TrashMessages do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:channel_id) }
    it { is_expected.to allow_values([1], (1..200).to_a).for(:message_ids) }
    it { is_expected.not_to allow_values([], (1..201).to_a).for(:message_ids) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    fab!(:current_user, :user)
    fab!(:chat_channel)
    fab!(:message1) { Fabricate(:chat_message, user: current_user, chat_channel: chat_channel) }
    fab!(:message2) { Fabricate(:chat_message, user: current_user, chat_channel: chat_channel) }
    let(:guardian) { Guardian.new(current_user) }
    let(:params) { { message_ids: [message1.id, message2.id], channel_id: chat_channel.id } }
    let(:dependencies) { { guardian: } }

    context "when params are not valid" do
      let(:params) { {} }

      it { is_expected.to fail_a_contract }
    end

    context "when params are valid" do
      context "when the user does not have permission to delete" do
        before { message1.update!(user: Fabricate(:admin)) }

        it { is_expected.to fail_a_policy(:can_delete_all_chat_messages) }
      end

      context "when the channel does not match the message" do
        let(:params) do
          { message_ids: [message1.id, message2.id], channel_id: Fabricate(:chat_channel).id }
        end

        it { is_expected.to fail_to_find_a_model(:messages) }
      end

      context "when the user has permission to delete" do
        it { is_expected.to run_successfully }

        it "trashes the messages" do
          result
          [message1, message2].each do |message|
            expect(Chat::Message.find_by(id: message.id)).to be_nil

            deleted_message = Chat::Message.unscoped.find_by(id: message.id)
            expect(deleted_message.deleted_by_id).to eq(current_user.id)
            expect(deleted_message.deleted_at).to be_within(1.minute).of(Time.zone.now)
          end
        end

        it "removes only deleted messages' pins and publishes the remaining count" do
          removed_pin =
            Fabricate(:chat_pinned_message, chat_message: message1, chat_channel: chat_channel)
          retained_message = Fabricate(:chat_message, chat_channel: chat_channel)
          retained_pin =
            Fabricate(
              :chat_pinned_message,
              chat_message: retained_message,
              chat_channel: chat_channel,
            )
          other_pin = Fabricate(:chat_pinned_message)

          events = MessageBus.track_publish { result }

          expect(result).to run_successfully
          expect(
            Chat::PinnedMessage.where(id: [removed_pin.id, retained_pin.id, other_pin.id]).pluck(
              :id,
            ),
          ).to contain_exactly(retained_pin.id, other_pin.id)
          unpin_events = events.select { |event| event.data["type"] == "unpin" }
          expect(unpin_events.map(&:channel)).to eq(["/chat/#{chat_channel.id}"])
          expect(unpin_events.map(&:data)).to eq(
            [
              {
                "type" => "unpin",
                "chat_message_id" => message1.id,
                "unpinned_by_id" => current_user.id,
                "pinned_message_count" => 1,
              },
            ],
          )
        end

        it "destroys watched thread notifications when a message started the thread" do
          thread = Fabricate(:chat_thread, original_message: message1)
          watcher = Fabricate(:user)
          thread.add(watcher, notification_level: :watching)
          notification =
            Fabricate(
              :notification,
              user: watcher,
              topic: nil,
              notification_type: Notification.types[:chat_watched_thread],
              data: { chat_thread_id: thread.id, description: message1.message }.to_json,
            )

          result

          expect(Notification.exists?(notification.id)).to eq(false)
        end

        it "destroys notifications for mentions" do
          mention1 =
            Fabricate(
              :user_chat_mention,
              chat_message: message1,
              notifications: [Fabricate(:notification)],
            )
          mention2 =
            Fabricate(
              :user_chat_mention,
              chat_message: message2,
              notifications: [Fabricate(:notification)],
            )

          result

          [mention1, mention2].each do |mention|
            mention = Chat::Mention.find_by(id: mention.id)
            expect(mention).to be_present
            expect(mention.notifications).to be_empty
          end
        end

        it "publishes associated Discourse and MessageBus events for multiple messages" do
          freeze_time
          messages = nil

          events =
            DiscourseEvent
              .track_events { messages = MessageBus.track_publish { result } }
              .select { |e| e[:event_name] == :chat_message_trashed }

          [message1, message2].each do |message|
            event = events.find { |e| e[:params].first.id == message.id }
            expect(event).to be_present
            expect(event[:params]).to eq([message, message.chat_channel, current_user])
          end

          message_data = messages.find { |m| m.channel == "/chat/#{chat_channel.id}" }.data
          expect(message_data).to eq(
            {
              "type" => "bulk_delete",
              "deleted_ids" => [message1.id, message2.id],
              "deleted_at" => message1.reload.deleted_at.iso8601(3),
            },
          )
        end

        it "does not publish the thread preview when a regular author bulk trashes the thread original" do
          chat_channel.update!(threading_enabled: true)
          author = Fabricate(:user)
          original = Fabricate(:chat_message, chat_channel:, user: author)
          thread = Fabricate(:chat_thread, channel: chat_channel, original_message: original)
          own_reply = Fabricate(:chat_message, chat_channel:, thread:, user: author)
          Fabricate(:chat_message, chat_channel:, thread:, message: "secret reply")

          messages =
            MessageBus.track_publish("/chat/#{chat_channel.id}") do
              described_class.call(
                params: {
                  channel_id: chat_channel.id,
                  message_ids: [original.id, own_reply.id],
                },
                guardian: Guardian.new(author),
              )
            end

          expect(messages.map { |m| m.data["type"] }).not_to include(
            "update_thread_original_message",
          )
        end

        it "updates the tracking to the last non-deleted channel message for users whose last_read_message_id was the trashed message" do
          other_message = Fabricate(:chat_message, chat_channel: chat_channel)
          membership_1 =
            Fabricate(
              :user_chat_channel_membership,
              chat_channel: chat_channel,
              last_read_message: message1,
            )
          membership_2 =
            Fabricate(
              :user_chat_channel_membership,
              chat_channel: chat_channel,
              last_read_message: message2,
            )
          membership_3 =
            Fabricate(
              :user_chat_channel_membership,
              chat_channel: chat_channel,
              last_read_message: other_message,
            )
          result
          expect(membership_1.reload.last_read_message_id).to eq(other_message.id)
          expect(membership_2.reload.last_read_message_id).to eq(other_message.id)
          expect(membership_3.reload.last_read_message_id).to eq(other_message.id)
        end

        it "updates the tracking to nil when there are no other messages left in the channnel" do
          membership_1 =
            Fabricate(
              :user_chat_channel_membership,
              chat_channel: chat_channel,
              last_read_message: message1,
            )
          membership_2 =
            Fabricate(
              :user_chat_channel_membership,
              chat_channel: chat_channel,
              last_read_message: message2,
            )
          result
          expect(membership_1.reload.last_read_message_id).to be_nil
          expect(membership_2.reload.last_read_message_id).to be_nil
        end

        it "updates the channel last_message_id to the previous message in the channel" do
          message3 = Fabricate(:chat_message, chat_channel: chat_channel, user: current_user)
          params[:message_ids] = [message2.id, message3.id]
          chat_channel.update!(last_message: message3)
          result
          expect(chat_channel.reload.last_message).to eq(message1)
        end

        context "when the message has a thread" do
          fab!(:thread) { Fabricate(:chat_thread, channel: chat_channel) }

          before do
            message1.update!(thread: thread)
            message2.update!(thread: thread, created_at: message1.created_at - 1.hour)
            thread.update!(last_message: message1)
            thread.original_message.update!(created_at: message1.created_at - 2.hours)
          end

          it "decrements the thread reply count" do
            thread.set_replies_count_cache(5)
            publishes = MessageBus.track_publish { result }
            expect(thread.replies_count_cache).to eq(3)
            updates =
              publishes.select { |event| event.data["type"] == "update_thread_original_message" }
            expect(updates.map { |event| event.data.dig("preview", "reply_count") }).to eq([3])
          end

          it "includes trashed broadcast replies in the channel bulk delete payload" do
            message2.update!(broadcasted: true)

            publishes = MessageBus.track_publish { result }
            channel_publish = publishes.find { |p| p.channel == "/chat/#{chat_channel.id}" }

            expect(channel_publish.data["type"]).to eq("bulk_delete")
            expect(channel_publish.data["deleted_ids"]).to eq([message2.id])
          end

          it "updates the tracking to the last non-deleted thread message for users whose last_read_message_id was the trashed message" do
            other_message = Fabricate(:chat_message, chat_channel: chat_channel, thread: thread)
            membership_1 =
              Fabricate(:user_chat_thread_membership, thread: thread, last_read_message: message1)
            membership_2 =
              Fabricate(:user_chat_thread_membership, thread: thread, last_read_message: message2)
            membership_3 =
              Fabricate(
                :user_chat_thread_membership,
                thread: thread,
                last_read_message: other_message,
              )
            result
            expect(membership_1.reload.last_read_message_id).to eq(other_message.id)
            expect(membership_2.reload.last_read_message_id).to eq(other_message.id)
            expect(membership_3.reload.last_read_message_id).to eq(other_message.id)
          end

          it "updates the tracking to nil when there are no other messages left in the thread" do
            membership_1 =
              Fabricate(:user_chat_thread_membership, thread: thread, last_read_message: message1)
            membership_2 =
              Fabricate(:user_chat_thread_membership, thread: thread, last_read_message: message2)
            result
            expect(membership_1.reload.last_read_message_id).to be_nil
            expect(membership_2.reload.last_read_message_id).to be_nil
          end

          it "updates the thread last_message_id to the previous message in the thread" do
            next_message =
              Fabricate(
                :chat_message,
                thread: thread,
                user: current_user,
                chat_channel: chat_channel,
              )
            params[:message_ids] = [message2.id, next_message.id]
            thread.update!(last_message: next_message)
            result
            expect(thread.reload.last_message).to eq(message1)
          end

          context "when there are no other messages left in the thread except the original message" do
            it "updates the thread last_message_id to the original message" do
              expect(thread.last_message).to eq(message1)
              result
              expect(thread.reload.last_message).to eq(thread.original_message)
            end
          end
        end

        context "when all messages are already deleted" do
          before do
            message1.trash!
            message2.trash!
          end

          it { is_expected.to fail_to_find_a_model(:messages) }
        end
      end
    end
  end
end
