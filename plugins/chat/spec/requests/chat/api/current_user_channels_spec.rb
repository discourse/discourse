# frozen_string_literal: true

describe Chat::Api::CurrentUserChannelsController do
  fab!(:current_user, :user)

  before do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
  end

  describe "#index" do
    context "as anonymous user" do
      it "returns an error" do
        get "/chat/api/me/channels"
        expect(response.status).to eq(403)
      end

      context "when anonymous users can view public chat channels" do
        before do
          SiteSetting.chat_allowed_groups =
            "#{Group::AUTO_GROUPS[:everyone]}|#{Group::AUTO_GROUPS[:anonymous_users]}"
        end

        it "returns public category channels without direct message channels" do
          public_channel = Fabricate(:category_channel)
          Fabricate(:chat_message, chat_channel: public_channel)
          Fabricate(:private_category_channel)
          Fabricate(:direct_message_channel)

          get "/chat/api/me/channels"

          expect(response.status).to eq(200)
          public_channels = response.parsed_body["public_channels"]

          expect(public_channels.map { |channel| channel["id"] }).to eq([public_channel.id])
          expect(public_channels.first["meta"]["can_join_chat_channel"]).to eq(true)
          expect(public_channels.first["meta"]["message_bus_last_ids"].keys).to eq(
            %w[channel_message_bus_last_id],
          )
          expect(response.parsed_body["direct_message_channels"]).to be_blank
        end

        it "omits global presence channel state" do
          Fabricate(:category_channel)

          get "/chat/api/me/channels"

          expect(response.status).to eq(200)
          expect(response.parsed_body).not_to have_key("global_presence_channel_state")
        end

        it "returns an error when public channels are disabled" do
          SiteSetting.enable_public_channels = false
          Fabricate(:category_channel)

          get "/chat/api/me/channels"

          expect(response.status).to eq(403)
        end
      end
    end

    context "as disallowed user" do
      before do
        SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:staff]
        sign_in(Fabricate(:user))
      end

      it "returns an error" do
        get "/chat/api/me/channels"

        expect(response.status).to eq(403)
      end
    end

    context "as allowed user" do
      fab!(:current_user, :user)

      before { sign_in(current_user) }

      it "returns public channels with memberships" do
        channel = Fabricate(:category_channel)
        channel.add(current_user)
        get "/chat/api/me/channels"

        expect(response.parsed_body["public_channels"][0]["id"]).to eq(channel.id)
      end

      it "queries channel unreads once per request" do
        channel = Fabricate(:category_channel)
        channel.add(current_user)
        Chat::ChannelUnreadsQuery.expects(:call).once.returns([])

        get "/chat/api/me/channels"

        expect(response.status).to eq(200)
      end

      it "escapes legacy upload filenames in last-message excerpts" do
        channel = Fabricate(:category_channel)
        channel.add(current_user)
        upload =
          Fabricate(
            :upload,
            original_filename: "<svg data-chat-channel-list-filename-xss='true'></svg>.png",
          )
        message = Fabricate(:chat_message, message: "", cooked: "", uploads: [upload])
        message.update!(excerpt: upload.original_filename)
        channel.update!(last_message: message)

        get "/chat/api/me/channels"

        expect(response.status).to eq(200)
        expect(response.parsed_body["public_channels"][0].dig("last_message", "excerpt")).to eq(
          "&lt;svg data-chat-channel-list-filename-xss=&#39;true&#39;&gt;&lt;/svg&gt;.png",
        )
        expect(response.body).not_to include(upload.original_filename)
      end

      context "with multiple direct messages" do
        fab!(:user_1, :user)
        fab!(:user_2, :user)
        fab!(:dm_channel_1, :direct_message)

        fab!(:direct_message_channel_1) do
          Fabricate(:direct_message_channel, chatable: dm_channel_1)
        end

        it "avoids N+1 queries with user custom fields" do
          custom_field_name = "#{Time.now.to_i}_custom_field"
          SiteSetting.public_user_custom_fields = custom_field_name

          Fabricate(
            :user_chat_channel_membership_for_dm,
            chat_channel: direct_message_channel_1,
            user: user_1,
            following: true,
          )

          Chat::DirectMessageUser.create!(direct_message: dm_channel_1, user: user_1)
          Chat::DirectMessageUser.create!(direct_message: dm_channel_1, user: user_2)
          user_1.upsert_custom_fields(custom_field_name => "first")
          user_2.upsert_custom_fields(custom_field_name => "second")

          sign_in(user_1)

          queries =
            track_sql_queries do
              get "/chat/api/me/channels"

              expect(response.status).to eq(200)
            end

          users =
            response.parsed_body["direct_message_channels"].flat_map do |channel|
              channel.dig("chatable", "users")
            end
          expect(users.map { |user| user.dig("custom_fields", custom_field_name) }).to include(
            "second",
          )
          expect(queries.count { |q| q.include?("user_custom_fields") }).to eq(1)
        end
      end

      context "with a watched thread" do
        fab!(:author, :user)
        fab!(:admin)
        fab!(:channel, :category_channel)
        fab!(:original_message) { Fabricate(:chat_message, chat_channel: channel, user: author) }
        fab!(:thread) do
          Fabricate(:chat_thread, channel: channel, original_message: original_message)
        end
        fab!(:seen_reply) do
          Fabricate(:chat_message, chat_channel: channel, thread: thread, user: author)
        end

        let(:channel_tracking) do
          response.parsed_body.dig("tracking", "channel_tracking", channel.id.to_s)
        end

        before do
          channel.update!(threading_enabled: true)
          channel.add(current_user)
          channel.add(author)
          channel.add(admin)
          thread.add(current_user, notification_level: Chat::NotificationLevels.all[:watching])
          thread.membership_for(current_user).update!(last_read_message_id: seen_reply.id)
          channel.membership_for(current_user).mark_read!(seen_reply.id)
        end

        def reply_in_thread(user, message, staged_id: nil)
          sign_in(user)
          post "/chat/#{channel.id}.json",
               params: {
                 message: message,
                 thread_id: thread.id,
                 staged_id: staged_id,
               }
          expect(response.status).to eq(200)
        end

        def trash_original_message
          sign_in(admin)
          delete "/chat/api/channels/#{channel.id}/messages/#{original_message.id}"
          expect(response.status).to eq(200)
        end

        it "counts replies posted while the thread is visible" do
          reply_in_thread(author, "visible reply")

          sign_in(current_user)
          get "/chat/api/me/channels"

          expect(channel_tracking["watched_threads_unread_count"]).to eq(1)
        end

        it "does not count replies posted after the thread's original message was trashed" do
          trash_original_message
          Group.refresh_automatic_groups_for_user!(current_user)
          events =
            MessageBus.track_publish do
              reply_in_thread(admin, "reply in a trashed thread", staged_id: "pending-reply")
            end
          watcher =
            MessageBus::Client.new(
              client_id: "watcher",
              user_id: current_user.id,
              group_ids:
                Chat.message_bus_group_ids_for(
                  current_user.belonging_to_group_ids,
                  user: current_user,
                ),
              message_bus: MessageBus,
            )
          channel_events =
            events.select do |event|
              event.channel == "/chat/#{channel.id}" ||
                event.channel.start_with?("/chat/#{channel.id}/")
            end
          expect(channel_events.select { |event| watcher.allowed?(event) }).to be_empty

          sent =
            channel_events.find do |event|
              event.channel == "/chat/#{channel.id}/thread/#{thread.id}" &&
                event.data["type"] == "sent"
            end
          expect(sent).to be_present
          expect(sent.user_ids).to include(admin.id)
          expect(sent.data["staged_id"]).to eq("pending-reply")

          sign_in(current_user)
          get "/chat/api/channels/#{channel.id}/threads/#{thread.id}/messages"
          expect(response.status).to eq(404)

          get "/chat/api/me/channels"

          expect(channel_tracking["watched_threads_unread_count"]).to eq(0)
        end
      end

      context "with multiple channels and category group moderation" do
        fab!(:group)
        fab!(:channel_1, :category_channel)
        fab!(:channel_2, :category_channel)
        fab!(:channel_3, :category_channel)

        before do
          SiteSetting.enable_category_group_moderation = true
          group.add(current_user)
          channel_1.add(current_user)
          channel_2.add(current_user)
          channel_3.add(current_user)

          # Make one channel have group moderation
          channel_2.chatable.category_moderation_groups.create!(group:)
        end

        it "avoids N+1 queries for category group moderator checks" do
          queries =
            track_sql_queries do
              get "/chat/api/me/channels"
              expect(response.status).to eq(200)
            end

          category_moderation_queries =
            queries.count do |query|
              query.start_with?(
                'SELECT "categories"."id" FROM "categories" INNER JOIN "category_moderation_groups"',
              )
            end

          request_and_feed_guardians = 2

          expect(category_moderation_queries).to be <= request_and_feed_guardians
        end
      end
    end
  end
end
