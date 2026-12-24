# frozen_string_literal: true

RSpec.describe Chat::Api::ChannelThreadMessagesController do
  fab!(:current_user, :user)
  fab!(:thread) do
    Fabricate(:chat_thread, channel: Fabricate(:chat_channel, threading_enabled: true))
  end

  before do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    thread.channel.add(current_user)
    sign_in(current_user)
  end

  describe "#index" do
    describe "success" do
      fab!(:message_1) { Fabricate(:chat_message, thread: thread, chat_channel: thread.channel) }
      fab!(:message_2) { Fabricate(:chat_message, chat_channel: thread.channel) }

      it "returns the thread's messages" do
        get "/chat/api/channels/#{thread.channel.id}/threads/#{thread.id}/messages"

        expect(response.status).to eq(200)
        expect(response.parsed_body["messages"].map { |m| m["id"] }).to contain_exactly(
          thread.original_message.id,
          message_1.id,
        )
        thread_json =
          response.parsed_body["messages"].find { |m| m["id"] == thread.original_message.id }[
            "thread"
          ]
        expect(thread_json).not_to have_key("original_message")
      end

      context "as anonymous user" do
        before do
          sign_out
          SiteSetting.chat_allowed_groups =
            "#{Group::AUTO_GROUPS[:everyone]}|#{Group::AUTO_GROUPS[:anonymous_users]}"
        end

        it "returns messages for a public category channel thread" do
          get "/chat/api/channels/#{thread.channel.id}/threads/#{thread.id}/messages"

          expect(response.status).to eq(200)
          expect(response.parsed_body["messages"].map { |message| message["id"] }).to eq(
            [thread.original_message.id, message_1.id],
          )
        end

        it "returns 404 when the thread original message is deleted" do
          thread.original_message.trash!

          get "/chat/api/channels/#{thread.channel.id}/threads/#{thread.id}/messages"

          expect(response.status).to eq(404)
          expect(response.parsed_body["error_type"]).to eq("not_found")
        end

        it "returns 404 when the thread original message was purged by retention" do
          SiteSetting.chat_channel_retention_days = 30
          thread.original_message.update_columns(created_at: 40.days.ago)
          thread.original_message.trash!
          Jobs::Chat::DeleteOldMessages.new.execute({})

          expect(Chat::Message.with_deleted.exists?(thread.original_message_id)).to eq(false)

          get "/chat/api/channels/#{thread.channel.id}/threads/#{thread.id}/messages"

          expect(response.status).to eq(404)
          expect(response.parsed_body["error_type"]).to eq("not_found")
        end
      end
    end

    context "when thread doesn’t exist" do
      it "returns a 404" do
        get "/chat/api/channels/#{thread.channel.id}/threads/-999/messages"

        expect(response.status).to eq(404)
      end
    end

    context "when target message doesn’t exist" do
      it "returns a 404" do
        get "/chat/api/channels/#{thread.channel.id}/threads/#{thread.id}/messages?target_message_id=-999"

        expect(response.status).to eq(404)
      end
    end

    context "when user can’t see channel" do
      fab!(:thread) do
        Fabricate(
          :chat_thread,
          channel: Fabricate(:private_category_channel, threading_enabled: true),
        )
      end

      it "returns a 403" do
        get "/chat/api/channels/#{thread.channel.id}/threads/#{thread.id}/messages"

        expect(response.status).to eq(403)
      end
    end

    context "when user can only see a readonly category channel" do
      fab!(:readonly_group) { Fabricate(:group, users: [current_user]) }
      fab!(:thread) do
        category =
          Fabricate(
            :private_category,
            group: readonly_group,
            permission_type: CategoryGroup.permission_types[:readonly],
          )
        channel = Fabricate(:category_channel, chatable: category, threading_enabled: true)
        Fabricate(:chat_thread, channel:)
      end
      fab!(:restricted_message) do
        Fabricate(
          :chat_message,
          chat_channel: thread.channel,
          thread:,
          message: "Confidential restricted thread history",
        )
      end

      it "does not expose the thread messages" do
        get "/chat/api/channels/#{thread.channel.id}/threads/#{thread.id}/messages"

        expect(response.status).to eq(403)
        expect(response.parsed_body["error_type"]).to eq("invalid_access")
        expect(response.body).not_to include(restricted_message.message)
      end
    end

    context "when page_size is above limit" do
      fab!(:message_3) { Fabricate(:chat_message, thread:, chat_channel: thread.channel) }

      it "clamps it to the max" do
        stub_const(Chat::Api::ChannelThreadMessagesController, "MAX_PAGE_SIZE", 1) do
          get "/chat/api/channels/#{thread.channel.id}/threads/#{thread.id}/messages?page_size=9999"

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body["messages"].size).to eq(1)
        end
      end
    end

    context "when params are invalid" do
      it "returns a 400" do
        get "/chat/api/channels/#{thread.channel.id}/threads/#{thread.id}/messages?direction=yolo"

        expect(response.status).to eq(400)
      end
    end
  end
end
