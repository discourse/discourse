# frozen_string_literal: true

RSpec.describe Chat::Api::ChannelMessageBroadcastController do
  fab!(:user)
  fab!(:other_user, :user)
  fab!(:channel) { Fabricate(:category_channel, threading_enabled: true) }
  fab!(:thread) { Fabricate(:chat_thread, channel:) }
  fab!(:reply) { Fabricate(:chat_message, chat_channel: channel, user:, thread:) }

  before do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    SiteSetting.chat_thread_improvements = true
    channel.add(user)
    sign_in(user)
  end

  describe "#create" do
    it "broadcasts a thread reply into the channel" do
      post "/chat/api/channels/#{channel.id}/messages/#{reply.id}/broadcast"

      expect(response.status).to eq(200)
      expect(reply.reload.broadcasted).to be(true)
    end

    it "returns a 422 when the channel has threading disabled" do
      channel.update!(threading_enabled: false)

      post "/chat/api/channels/#{channel.id}/messages/#{reply.id}/broadcast"

      expect(response.status).to eq(422)
      expect(reply.reload.broadcasted).to be(false)
    end

    it "returns a 403 for a user who is not the author" do
      channel.add(other_user)
      sign_in(other_user)

      post "/chat/api/channels/#{channel.id}/messages/#{reply.id}/broadcast"
      expect(response.status).to eq(403)
    end

    context "when the thread original message has been trashed" do
      before { thread.original_message.trash!(Discourse.system_user) }

      it "returns a 403 and does not broadcast the reply" do
        post "/chat/api/channels/#{channel.id}/messages/#{reply.id}/broadcast"

        expect(response.status).to eq(403)
        expect(reply.reload.broadcasted).to be(false)
      end
    end

    context "when the channel is a direct message the user does not participate in" do
      fab!(:participant_a, :user)
      fab!(:participant_b, :user)
      fab!(:moderator, :moderator)
      fab!(:dm_channel) do
        Fabricate(
          :direct_message_channel,
          users: [participant_a, participant_b],
          threading_enabled: true,
        )
      end
      fab!(:dm_original_message) do
        Fabricate(:chat_message, chat_channel: dm_channel, user: participant_a)
      end
      fab!(:dm_thread) do
        Fabricate(:chat_thread, channel: dm_channel, original_message: dm_original_message)
      end
      fab!(:dm_reply) do
        Fabricate(:chat_message, chat_channel: dm_channel, user: participant_a, thread: dm_thread)
      end

      it "returns a 403 for a moderator who is not a participant" do
        sign_in(moderator)

        publishes =
          MessageBus.track_publish do
            post "/chat/api/channels/#{dm_channel.id}/messages/#{dm_reply.id}/broadcast"
          end

        expect(response.status).to eq(403)
        expect(dm_reply.reload.broadcasted).to be(false)
        expect(dm_channel.reload.last_message_id).not_to eq(dm_reply.id)
        expect(publishes.map(&:channel)).not_to include("/chat/#{dm_channel.id}")
      end

      it "still allows a participant to broadcast the reply" do
        sign_in(participant_a)

        post "/chat/api/channels/#{dm_channel.id}/messages/#{dm_reply.id}/broadcast"

        expect(response.status).to eq(200)
        expect(dm_reply.reload.broadcasted).to be(true)
      end

      it "does not let a non-participant moderator remove an existing broadcast" do
        dm_reply.update!(broadcasted: true)
        sign_in(moderator)

        delete "/chat/api/channels/#{dm_channel.id}/messages/#{dm_reply.id}/broadcast"

        expect(response.status).to eq(403)
        expect(dm_reply.reload.broadcasted).to be(true)
      end
    end
  end

  describe "#destroy" do
    it "removes a broadcasted reply from the channel" do
      reply.update!(broadcasted: true)

      delete "/chat/api/channels/#{channel.id}/messages/#{reply.id}/broadcast"

      expect(response.status).to eq(200)
      expect(reply.reload.broadcasted).to be(false)
    end
  end
end
