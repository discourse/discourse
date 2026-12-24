# frozen_string_literal: true

RSpec.describe Chat::Api::ChannelMessagesController do
  fab!(:current_user, :user)

  before do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
  end

  describe "#index" do
    fab!(:channel, :chat_channel)

    before do
      channel.add(current_user)
      sign_in(current_user)
    end

    describe "success" do
      fab!(:message_1) { Fabricate(:chat_message, chat_channel: channel) }
      fab!(:message_2, :chat_message)

      it "returns messages from the requested channel" do
        get "/chat/api/channels/#{channel.id}/messages"

        expect(response.status).to eq(200)
        expect(response.parsed_body["messages"].map { |m| m["id"] }).to contain_exactly(
          message_1.id,
        )
      end

      context "as anonymous user" do
        before do
          delete "/session/#{current_user.username}.json"
          SiteSetting.chat_allowed_groups =
            "#{Group::AUTO_GROUPS[:everyone]}|#{Group::AUTO_GROUPS[:anonymous_users]}"
        end

        it "returns messages for a public category channel" do
          thread = Fabricate(:chat_thread, channel:, original_message: message_1)
          thread_reply = Fabricate(:chat_message, chat_channel: channel, thread:)

          get "/chat/api/channels/#{channel.id}/messages"

          expect(response.status).to eq(200)
          expect(response.parsed_body["messages"].map { |message| message["id"] }).to eq(
            [message_1.id, thread_reply.id],
          )
        end

        it "returns an error for a direct message channel" do
          direct_message_channel =
            Fabricate(:direct_message_channel, group: true, users: Fabricate.times(3, :user))

          get "/chat/api/channels/#{direct_message_channel.id}/messages"

          expect(response.status).to eq(403)
        end

        it "skips bookmark queries" do
          queries =
            track_sql_queries do
              get "/chat/api/channels/#{channel.id}/messages"
              expect(response.status).to eq(200)
            end

          bookmark_queries = queries.select { |query| query.include?('FROM "bookmarks"') }

          expect(bookmark_queries).to be_empty
        end
      end
    end

    context "when params are invalid" do
      it "returns a 400" do
        get "/chat/api/channels/#{channel.id}/messages?page_size=0"

        expect(response.status).to eq(400)
      end
    end

    context "when readonly mode" do
      fab!(:message_1) { Fabricate(:chat_message, chat_channel: channel) }

      before { Discourse.enable_readonly_mode }
      after { Discourse.disable_readonly_mode }

      it "returns messages in read-only mode" do
        get "/chat/api/channels/#{channel.id}/messages"

        expect(response.status).to eq(200)
      end
    end

    context "when channel doesn’t exist" do
      it "returns a 404" do
        get "/chat/api/channels/-999/messages"

        expect(response.status).to eq(404)
      end
    end

    context "when target message doesn’t exist" do
      it "returns a 404" do
        get "/chat/api/channels/#{channel.id}/messages?target_message_id=-999"

        expect(response.status).to eq(404)
      end
    end

    context "when the target message is the trashed original message of a thread" do
      fab!(:channel) { Fabricate(:category_channel, threading_enabled: true) }
      fab!(:original_message) do
        Fabricate(:chat_message, chat_channel: channel, user: current_user)
      end
      fab!(:thread) do
        Fabricate(:chat_thread, channel:, original_message:, title: "Hidden thread title")
      end
      fab!(:reply) { Fabricate(:chat_message, chat_channel: channel, thread:) }

      before do
        thread.update!(last_message: reply)
        original_message.trash!(current_user)
      end

      it "does not return the thread to the author of the original message" do
        get "/chat/api/channels/#{channel.id}/messages?target_message_id=#{original_message.id}"

        expect(response.status).to eq(200)
        expect(response.parsed_body["messages"]).to contain_exactly(
          a_hash_including("id" => original_message.id),
        )
        expect(response.parsed_body["messages"].first).not_to have_key("thread")
      end

      it "returns the thread to a moderator" do
        sign_in(Fabricate(:admin))

        get "/chat/api/channels/#{channel.id}/messages?target_message_id=#{original_message.id}"

        expect(response.status).to eq(200)
        expect(response.parsed_body["messages"].first.dig("thread", "id")).to eq(thread.id)
      end
    end

    context "when user can’t see channel" do
      fab!(:channel, :private_category_channel)

      it "returns a 403" do
        get "/chat/api/channels/#{channel.id}/messages"

        expect(response.status).to eq(403)
      end
    end

    context "when user can only see a readonly category channel" do
      fab!(:readonly_group) { Fabricate(:group, users: [current_user]) }
      fab!(:channel) do
        category =
          Fabricate(
            :private_category,
            group: readonly_group,
            permission_type: CategoryGroup.permission_types[:readonly],
          )
        Fabricate(:category_channel, chatable: category)
      end
      fab!(:restricted_message) do
        Fabricate(
          :chat_message,
          chat_channel: channel,
          message: "Confidential restricted channel history",
        )
      end

      it "does not expose the channel messages" do
        get "/chat/api/channels/#{channel.id}/messages"

        expect(response.status).to eq(403)
        expect(response.parsed_body["error_type"]).to eq("invalid_access")
        expect(response.body).not_to include(restricted_message.message)
      end
    end

    context "when logged-in user can only read an anonymous-public category channel" do
      fab!(:channel) do
        category = Fabricate(:category)
        category.set_permissions(everyone: :readonly)
        category.save!
        Fabricate(:category_channel, chatable: category)
      end
      fab!(:message) { Fabricate(:chat_message, chat_channel: channel) }

      before do
        SiteSetting.chat_allowed_groups =
          "#{Group::AUTO_GROUPS[:everyone]}|#{Group::AUTO_GROUPS[:anonymous_users]}"
      end

      it "exposes the same channel messages anonymous users can read" do
        expect(current_user.guardian.can_join_chat_channel?(channel)).to eq(false)
        expect(current_user.guardian.can_preview_anonymous_public_chat_channel?(channel)).to eq(
          true,
        )

        get "/chat/api/channels/#{channel.id}/messages"

        expect(response.status).to eq(200)
        expect(response.parsed_body["messages"].map { |message| message["id"] }).to contain_exactly(
          message.id,
        )
      end
    end

    context "when page_size is above limit" do
      fab!(:messages) { Fabricate.times(5, :chat_message, chat_channel: channel) }

      it "clamps it to the max" do
        stub_const(Chat::Api::ChannelMessagesController, "MAX_PAGE_SIZE", 1) do
          get "/chat/api/channels/#{channel.id}/messages?page_size=9999"

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body["messages"].size).to eq(1)
        end
      end
    end

    context "with user status enabled" do
      before { SiteSetting.enable_user_status = true }

      it "preloads user_options to avoid N+1 queries" do
        3.times do
          user = Fabricate(:user)
          Fabricate(:user_status, user:)
          msg = Fabricate(:chat_message, chat_channel: channel, user:)
          mentioned = Fabricate(:user)
          Fabricate(:user_status, user: mentioned)
          Fabricate(:user_chat_mention, chat_message: msg, user: mentioned)
        end

        get "/chat/api/channels/#{channel.id}/messages"

        queries = track_sql_queries { get "/chat/api/channels/#{channel.id}/messages" }
        user_option_queries = queries.select { |q| q.include?('"user_options"') }

        expect(user_option_queries.size).to eq(2)
      end

      it "preloads thread original message mentions to avoid N+1 queries" do
        channel.update!(threading_enabled: true)

        3.times do
          original_message = Fabricate(:chat_message, chat_channel: channel)
          thread = Fabricate(:chat_thread, channel: channel, original_message: original_message)
          mentioned = Fabricate(:user)
          mentioned.set_status!("status", "wave")
          Fabricate(:user_chat_mention, chat_message: original_message, user: mentioned)
          reply =
            Fabricate(:chat_message, chat_channel: channel, thread: thread, message: "thread reply")
          thread.update!(last_message: reply)
        end

        get "/chat/api/channels/#{channel.id}/messages"

        queries = track_sql_queries { get "/chat/api/channels/#{channel.id}/messages" }
        mention_queries =
          queries.select { |q| q.include?('"chat_mentions"') && q.include?("chat_message_id") }

        expect(mention_queries.size).to eq(1)
      end
    end
  end

  describe "#create" do
    context "when signed in as a channel member" do
      fab!(:channel, :chat_channel)

      before do
        channel.add(current_user)
        sign_in(current_user)
      end

      let(:blocks) { nil }
      let(:message) { "test" }
      let(:force_thread) { nil }
      let(:in_reply_to_id) { nil }
      let(:params) do
        {
          in_reply_to_id: in_reply_to_id,
          message: message,
          blocks: blocks,
          force_thread: force_thread,
        }
      end

      before { sign_in(current_user) }

      context "when a recipient limits direct messages to specific users" do
        fab!(:recipient, :user)
        fab!(:allowed_user, :user)
        fab!(:channel) { Fabricate(:direct_message_channel, users: [current_user, recipient]) }

        before { SiteSetting.direct_message_enabled_groups = Group::AUTO_GROUPS[:everyone] }

        it "does not let an excluded existing participant send another message" do
          expect { post "/chat/#{channel.id}.json", params: params }.to change {
            channel.chat_messages.count
          }.by(1)
          expect(response).to have_http_status(:ok)
          expect(response.parsed_body["message_id"]).to eq(channel.chat_messages.last.id)

          sign_in(recipient)
          put "/u/#{recipient.username}.json",
              params: {
                enable_allowed_pm_users: true,
                allowed_pm_usernames: allowed_user.username,
              }

          expect(response).to have_http_status(:ok)
          expect(response.parsed_body.dig("user", "id")).to eq(recipient.id)
          expect(AllowedPmUser.exists?(user: recipient, allowed_pm_user: allowed_user)).to eq(true)

          sign_in(current_user)
          expect {
            post "/chat/#{channel.id}.json", params: params.merge(message: "excluded message")
          }.not_to change { channel.chat_messages.count }

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.parsed_body["errors"]).to contain_exactly(
            I18n.t("chat.errors.not_accepting_dms", username: recipient.username),
          )
        end
      end

      context "when the channel is a named two-person direct message" do
        fab!(:recipient, :user)
        fab!(:channel) do
          Fabricate(
            :direct_message_channel,
            group: true,
            name: "Private chat",
            users: [current_user, recipient],
          )
        end

        before { SiteSetting.direct_message_enabled_groups = Group::AUTO_GROUPS[:everyone] }

        it "enforces the recipient's communication restrictions" do
          recipient.user_option.update!(allow_private_messages: false)

          expect { post "/chat/#{channel.id}.json", params: params }.not_to change {
            channel.chat_messages.count
          }

          expect(response).to have_http_status(:unprocessable_entity)
          expect(response.parsed_body["errors"]).to contain_exactly(
            I18n.t("chat.errors.not_accepting_dms", username: recipient.username),
          )
        end
      end

      context "when the channel is a genuine multi-person group direct message" do
        fab!(:recipient, :user)
        fab!(:third_user, :user)
        fab!(:channel) do
          Fabricate(
            :direct_message_channel,
            group: true,
            name: "Group chat",
            users: [current_user, recipient, third_user],
          )
        end

        before { SiteSetting.direct_message_enabled_groups = Group::AUTO_GROUPS[:everyone] }

        it "still allows messaging even when a recipient disallows direct messages" do
          recipient.user_option.update!(allow_private_messages: false)

          expect { post "/chat/#{channel.id}.json", params: params }.to change {
            channel.chat_messages.count
          }.by(1)

          expect(response).to have_http_status(:ok)
        end
      end

      context "when a channel member has lost access to the channel's category" do
        fab!(:group)
        fab!(:private_category) { Fabricate(:private_category, group: group) }
        fab!(:channel) { Fabricate(:category_channel, chatable: private_category) }
        fab!(:removed_user) { Fabricate(:user, refresh_auto_groups: true) }

        let(:message) { "@all this is a secret message" }

        before do
          Jobs.run_immediately!
          group.add(current_user)
          group.add(removed_user)
          channel.add(removed_user)
          GroupUser.where(group: group, user: removed_user).delete_all
        end

        it "does not send channel-wide mention notifications to the removed user" do
          messages =
            MessageBus.track_publish("/chat/notification-alert/#{removed_user.id}") do
              post "/chat/#{channel.id}.json", params: params
            end

          expect(response.status).to eq(200)
          expect(messages).to be_empty
          expect(
            Notification.where(
              user: removed_user,
              notification_type: Notification.types[:chat_mention],
            ),
          ).to be_empty
        end

        it "still notifies members who retain access" do
          other_member = Fabricate(:user, refresh_auto_groups: true)
          group.add(other_member)
          channel.add(other_member)

          post "/chat/#{channel.id}.json", params: params

          expect(response.status).to eq(200)
          expect(
            Notification.where(
              user: other_member,
              notification_type: Notification.types[:chat_mention],
            ),
          ).to exist
        end
      end

      context "when a watching user ignores the sender in a category channel" do
        fab!(:watcher, :user)
        fab!(:watcher_membership) do
          Fabricate(
            :user_chat_channel_membership,
            user: watcher,
            chat_channel: channel,
            notification_level: Chat::UserChatChannelMembership::NOTIFICATION_LEVELS[:always],
          )
        end

        before do
          Jobs.run_immediately!
          Fabricate(:ignored_user, user: watcher, ignored_user: current_user)
        end

        it "does not publish a notification alert to the watcher" do
          messages =
            MessageBus.track_publish("/chat/notification-alert/#{watcher.id}") do
              post "/chat/#{channel.id}.json", params: params
            end

          expect(response).to have_http_status(:ok)
          expect(messages).to be_empty
        end
      end

      it "publishes unread-tracking payloads with millisecond created_at" do
        SiteSetting.chat_thread_improvements = true
        channel.update!(threading_enabled: true)
        thread = Fabricate(:chat_thread, channel: channel)
        reply_created_at = Time.zone.parse("2026-01-01 12:00:00.200")

        published =
          MessageBus.track_publish(Chat::Publisher.new_messages_message_bus_channel(channel.id)) do
            freeze_time(reply_created_at) do
              post "/chat/#{channel.id}.json",
                   params: params.merge(thread_id: thread.id, broadcast: true)
            end
          end

        expect(response).to have_http_status(:ok)
        expect(published.map { |event| event.data[:type] }).to contain_exactly("channel", "thread")
        published.each do |event|
          created_at = Time.iso8601(event.data.dig(:message, :created_at))
          expect(created_at).to eq(reply_created_at)
        end
      end

      context "when the message is a reply in a thread whose original message was trashed" do
        fab!(:threading_channel) { Fabricate(:category_channel, threading_enabled: true) }
        fab!(:original_message) do
          Fabricate(
            :chat_message,
            chat_channel: threading_channel,
            message: "thread original secret",
          )
        end
        fab!(:thread) do
          Fabricate(:chat_thread, channel: threading_channel, original_message: original_message)
        end
        fab!(:hidden_reply) do
          Fabricate(
            :chat_message,
            chat_channel: threading_channel,
            thread: thread,
            message: "thread reply secret",
          )
        end

        before do
          threading_channel.add(current_user)
          original_message.trash!
        end

        it "does not create the message or publish the hidden reply as in_reply_to" do
          published =
            MessageBus.track_publish("/chat/#{threading_channel.id}/thread/#{thread.id}") do
              expect {
                post "/chat/#{threading_channel.id}.json",
                     params: params.merge(in_reply_to_id: hidden_reply.id)
              }.not_to change { threading_channel.chat_messages.count }
            end

          expect(response.status).to eq(404)
          expect(published).to be_empty
        end

        it "does not create the message when the hidden thread is supplied directly" do
          expect {
            post "/chat/#{threading_channel.id}.json", params: params.merge(thread_id: thread.id)
          }.not_to change { threading_channel.chat_messages.count }

          expect(response.status).to eq(404)
        end
      end

      context "when force_thread param is given" do
        let!(:message) { Fabricate(:chat_message, chat_channel: channel) }

        let(:force_thread) { true }
        let(:in_reply_to_id) { message.id }

        it "ignores it" do
          expect { post "/chat/#{channel.id}.json", params: params }.not_to change {
            Chat::Thread.where(force: true).count
          }
        end
      end

      context "when blocks is provided" do
        context "when user is not a bot" do
          let(:blocks) do
            [
              {
                type: "actions",
                elements: [{ type: "button", text: { type: "plain_text", text: "Click Me" } }],
              },
            ]
          end

          it "raises invalid access" do
            post "/chat/#{channel.id}.json", params: params

            expect(response.status).to eq(403)
          end
        end
      end

      context "when message is too long" do
        let(:message) { "a" * 25_000 }

        it "does not create the message" do
          expect { post "/chat/#{channel.id}.json", params: params }.not_to change {
            Chat::Message.count
          }
          expect(response.status).to eq(400)
          expect(response.parsed_body["errors"]).to eq(
            [
              "Message is too long (maximum is #{SiteSetting.chat_maximum_message_length} characters)",
            ],
          )
        end
      end
    end

    context "with category and direct message channels" do
      fab!(:admin)
      fab!(:user)
      fab!(:category)

      let(:message) { "This is a message" }

      describe "for category" do
        fab!(:chat_channel) do
          Fabricate(:category_channel, chatable: category, threading_enabled: true)
        end

        before do
          chat_channel.add(user)
          sign_in(user)
        end

        context "when posting to a restricted category channel" do
          fab!(:readonly_user, :user)
          fab!(:readonly_group) { Fabricate(:group, users: [readonly_user]) }
          fab!(:posting_group) { Fabricate(:group, users: [user]) }
          fab!(:category) do
            Fabricate(
              :private_category,
              group: posting_group,
              permission_type: CategoryGroup.permission_types[:create_post],
            )
          end
          fab!(:chat_channel) do
            Fabricate(:category_channel, chatable: category, threading_enabled: true)
          end

          before do
            # Both groups are chat-allowed so category permission is the only difference.
            SiteSetting.chat_allowed_groups = "#{posting_group.id}|#{readonly_group.id}"
            readonly_user.user_option.update!(chat_enabled: true)
            CategoryGroup.create!(
              category: category,
              group: readonly_group,
              permission_type: CategoryGroup.permission_types[:readonly],
            )
          end

          it "does not deliver restricted messages to readonly category members" do
            chat_message_bus_channel = Chat::Publisher.root_message_bus_channel(chat_channel.id)
            last_message_id = MessageBus.last_id(chat_message_bus_channel)

            sign_in(readonly_user)
            get "/chat/api/channels/#{chat_channel.id}/messages"

            expect(response.status).to eq(403)
            expect(response.parsed_body["error_type"]).to eq("invalid_access")

            sign_in(user)
            post "/chat/#{chat_channel.id}.json", params: { message: message }

            expect(response.status).to eq(200)
            expect(response.parsed_body["message_id"]).to be_present

            sign_in(readonly_user)
            post "/message-bus/#{SecureRandom.hex}/poll",
                 params: {
                   chat_message_bus_channel => last_message_id,
                 },
                 headers: {
                   "HTTP_DONT_CHUNK" => "true",
                 },
                 as: :json

            expect(response.status).to eq(200)
            expect(response.body).not_to include(message)

            sign_in(user)
            post "/message-bus/#{SecureRandom.hex}/poll",
                 params: {
                   chat_message_bus_channel => last_message_id,
                 },
                 headers: {
                   "HTTP_DONT_CHUNK" => "true",
                 },
                 as: :json

            expect(response.status).to eq(200)
            expect(response.body).to include(message)
          end
        end

        context "when current user is silenced" do
          before { UserSilencer.new(user).silence }

          it "raises invalid access" do
            post "/chat/#{chat_channel.id}.json", params: { message: message }
            expect(response.status).to eq(403)
          end
        end

        it "errors for regular user when chat is staff-only" do
          SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:staff]

          post "/chat/#{chat_channel.id}.json", params: { message: message }
          expect(response.status).to eq(403)
        end

        it "errors when the user isn't member of the channel" do
          chat_channel.membership_for(user).destroy!

          post "/chat/#{chat_channel.id}.json", params: { message: message }
          expect(response.status).to eq(404)
        end

        it "errors when the user is not staff and the channel is not open" do
          chat_channel.update(status: :closed)
          post "/chat/#{chat_channel.id}.json", params: { message: message }
          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to include(
            I18n.t("chat.errors.channel_new_message_disallowed.closed"),
          )
        end

        it "keeps quoted messages intact when a wildcard censored word matches their HTML" do
          Fabricate(:watched_word, word: "darn*", action: WatchedWord.actions[:censor])

          post "/chat/#{chat_channel.id}.json", params: { message: <<~MD }
          [chat quote="alice;1;2026-01-01T00:00:00Z"]
          ![a style=position:fixed;inset:0 b](http://example.com/darn)
          [/chat]
        MD

          expect(response.status).to eq(200)
          image = Nokogiri::HTML5.fragment(Chat::Message.last.cooked).at_css("img")
          expect(image.to_h).to eq(
            "src" => "http://example.com/darn",
            "alt" => "a style=position:fixed;inset:0 b",
          )
        end

        context "when mentioning a group whose member list is hidden from the sender" do
          fab!(:hidden_group_member) { Fabricate(:user, refresh_auto_groups: true) }
          fab!(:hidden_members_group) do
            Fabricate(
              :public_group,
              mentionable_level: Group::ALIAS_LEVELS[:everyone],
              members_visibility_level: Group.visibility_levels[:staff],
              users: [hidden_group_member],
            )
          end

          it "does not reveal hidden group members in the invitation notice" do
            Jobs.run_immediately!

            messages =
              MessageBus.track_publish("/chat/#{chat_channel.id}") do
                post "/chat/#{chat_channel.id}.json",
                     params: {
                       message: "hello @#{hidden_members_group.name}",
                     }
              end

            expect(response.status).to eq(200)

            notices = messages.select { |m| m.data[:type] == "notice" }
            expect(notices).to be_empty
          end
        end

        context "when the user is staff" do
          fab!(:user, :admin)

          it "errors when the channel is not open or closed" do
            chat_channel.update(status: :closed)
            post "/chat/#{chat_channel.id}.json", params: { message: message }
            expect(response.status).to eq(200)

            chat_channel.update(status: :read_only)
            post "/chat/#{chat_channel.id}.json", params: { message: message }
            expect(response.status).to eq(422)
            expect(response.parsed_body["errors"]).to include(
              I18n.t("chat.errors.channel_new_message_disallowed.read_only"),
            )
          end
        end

        context "when the regular user is following the channel" do
          fab!(:message_1) { Fabricate(:chat_message, chat_channel: chat_channel) }
          fab!(:membership) do
            Chat::UserChatChannelMembership.create(
              user: user,
              chat_channel: chat_channel,
              following: true,
              last_read_message_id: message_1.id,
            )
          end

          it "sends a message for regular user when staff-only is disabled and they are following channel" do
            expect {
              post "/chat/#{chat_channel.id}.json", params: { message: message }
            }.to change { Chat::Message.count }.by(1)
            expect(response.status).to eq(200)
            expect(Chat::Message.last.message).to eq(message)
          end

          it "updates the last_read_message_id for the user who sent the message" do
            sign_in(user)
            post "/chat/#{chat_channel.id}.json", params: { message: message }
            expect(response.status).to eq(200)
            expect(membership.reload.last_read_message_id).to eq(Chat::Message.last.id)
          end

          it "publishes user tracking state using the new chat message as the last_read_message_id" do
            messages =
              MessageBus.track_publish(
                Chat::Publisher.user_tracking_state_message_bus_channel(user.id),
              ) { post "/chat/#{chat_channel.id}.json", params: { message: message } }
            expect(response.status).to eq(200)
            expect(messages.first.data["last_read_message_id"]).to eq(Chat::Message.last.id)
          end

          context "when sending a message in a thread" do
            fab!(:thread) do
              Fabricate(:chat_thread, channel: chat_channel, original_message: message_1)
            end

            it "does not update the last_read_message_id for the user who sent the message" do
              post "/chat/#{chat_channel.id}.json",
                   params: {
                     message: message,
                     thread_id: thread.id,
                   }
              expect(response.status).to eq(200)
              expect(membership.reload.last_read_message_id).to eq(message_1.id)
            end

            it "publishes user tracking state using the old membership last_read_message_id" do
              messages =
                MessageBus.track_publish(
                  Chat::Publisher.user_tracking_state_message_bus_channel(user.id),
                ) do
                  post "/chat/#{chat_channel.id}.json",
                       params: {
                         message: message,
                         thread_id: thread.id,
                       }
                end
              expect(response.status).to eq(200)
              expect(messages.first.data["last_read_message_id"]).to eq(message_1.id)
            end

            context "when thread is not part of the provided channel" do
              let!(:another_channel) { Fabricate(:category_channel) }

              before { another_channel.add(user) }

              it "returns an error" do
                post "/chat/#{another_channel.id}.json",
                     params: {
                       message: message,
                       thread_id: thread.id,
                     }
                expect(response).to have_http_status :unprocessable_entity
                expect(response.parsed_body["errors"]).to include(
                  /thread is not part of the provided channel/i,
                )
              end
            end

            context "when provided thread does not match `reply_to_id`" do
              let!(:another_thread) { Fabricate(:chat_thread, channel: chat_channel) }

              it "returns an error" do
                post "/chat/#{chat_channel.id}.json",
                     params: {
                       message: message,
                       in_reply_to_id: message_1.id,
                       thread_id: another_thread.id,
                     }
                expect(response).to have_http_status :unprocessable_entity
                expect(response.parsed_body["errors"]).to include(/does not match parent message/)
              end
            end
          end
        end
      end

      describe "for direct message" do
        fab!(:user1) { Fabricate(:user, refresh_auto_groups: true) }
        fab!(:user2) { Fabricate(:user, refresh_auto_groups: true) }
        fab!(:chatable) { Fabricate(:direct_message, users: [user1, user2]) }
        fab!(:direct_message_channel) { Fabricate(:direct_message_channel, chatable: chatable) }

        it "forces users to follow the channel" do
          direct_message_channel.remove(user2)

          Chat::Publisher.expects(:publish_new_channel).once

          sign_in(user1)

          post "/chat/#{direct_message_channel.id}.json", params: { message: message }

          expect(Chat::UserChatChannelMembership.find_by(user_id: user2.id).following).to be true
        end

        it "doesn’t call publish new channel when already following" do
          Chat::Publisher.expects(:publish_new_channel).never

          sign_in(user1)

          post "/chat/#{direct_message_channel.id}.json", params: { message: message }
        end

        it "errors when the user is not part of the direct message channel" do
          Chat::UserChatChannelMembership.where(user_id: user1.id).destroy_all
          Chat::DirectMessageUser.find_by(user: user1, direct_message: chatable).destroy!

          sign_in(user1)
          post "/chat/#{direct_message_channel.id}.json", params: { message: message }
          expect(response.status).to eq(404)

          Chat::UserChatChannelMembership.find_by(user_id: user2.id).update!(following: true)
          sign_in(user2)
          post "/chat/#{direct_message_channel.id}.json", params: { message: message }
          expect(response.status).to eq(200)
        end

        context "when current user is silenced" do
          before do
            sign_in(user1)
            UserSilencer.new(user1).silence
          end

          it "raises invalid access" do
            post "/chat/#{direct_message_channel.id}.json", params: { message: message }
            expect(response.status).to eq(403)
          end
        end

        context "if any of the direct message users is ignoring the acting user" do
          before do
            IgnoredUser.create!(user: user2, ignored_user: user1, expiring_at: 1.day.from_now)
          end

          it "does not force them to follow the channel or send a publish_new_channel message" do
            direct_message_channel.remove(user2)

            Chat::Publisher.expects(:publish_new_channel).never

            sign_in(user1)
            post "/chat/#{direct_message_channel.id}.json", params: { message: message }

            expect(Chat::UserChatChannelMembership.find_by(user_id: user2.id).following).to be false
          end
        end
      end
    end
  end

  describe "#destroy" do
    fab!(:admin)

    RSpec.shared_examples "chat_message_deletion" do
      it "doesn't allow a user to delete another user's message" do
        sign_in(other_user)

        delete "/chat/api/channels/#{message.chat_channel_id}/messages/#{message.id}.json"
        expect(response.status).to eq(403)
      end

      it "doesn't allow a silenced user to delete their message" do
        sign_in(other_user)
        UserSilencer.new(other_user).silence

        delete "/chat/api/channels/#{message.chat_channel_id}/messages/#{other_user_message.id}.json"
        expect(response.status).to eq(403)
      end

      it "allows admin to delete others' messages" do
        sign_in(admin)

        expect {
          delete "/chat/api/channels/#{message.chat_channel_id}/messages/#{message.id}.json"
        }.to change { Chat::Message.count }.by(-1)
        expect(response.status).to eq(200)
      end

      it "does not allow message delete when chat channel is read_only" do
        sign_in(message.user)

        chat_channel.update!(status: :read_only)
        expect {
          delete "/chat/api/channels/#{message.chat_channel_id}/messages/#{message.id}.json"
        }.not_to change { Chat::Message.count }
        expect(response.status).to eq(403)

        sign_in(admin)
        delete "/chat/api/channels/#{message.chat_channel_id}/messages/#{message.id}.json"
        expect(response.status).to eq(403)
      end

      it "only allows admin to delete when chat channel is closed" do
        sign_in(admin)

        chat_channel.update!(status: :read_only)
        expect {
          delete "/chat/api/channels/#{message.chat_channel_id}/messages/#{message.id}.json"
        }.not_to change { Chat::Message.count }
        expect(response.status).to eq(403)

        chat_channel.update!(status: :closed)
        expect {
          delete "/chat/api/channels/#{message.chat_channel_id}/messages/#{message.id}.json"
        }.to change { Chat::Message.count }.by(-1)
        expect(response.status).to eq(200)
      end
    end

    describe "for category" do
      fab!(:user_2, :user)
      fab!(:chat_channel)
      fab!(:message) { Fabricate(:chat_message, chat_channel: chat_channel, user: current_user) }
      fab!(:user_2_message) { Fabricate(:chat_message, chat_channel: chat_channel, user: user_2) }

      it_behaves_like "chat_message_deletion" do
        let(:other_user) { user_2 }
        let(:other_user_message) { user_2_message }
      end

      it "allows users to delete their own messages" do
        sign_in(current_user)
        expect {
          delete "/chat/api/channels/#{message.chat_channel_id}/messages/#{message.id}.json"
        }.to change { Chat::Message.count }.by(-1)
        expect(response.status).to eq(200)
      end
    end

    describe "for dm channel" do
      fab!(:user_2, :user)
      fab!(:chat_channel) { Fabricate(:direct_message_channel, users: [current_user, user_2]) }
      fab!(:message) { Fabricate(:chat_message, chat_channel: chat_channel, user: current_user) }
      fab!(:user_2_message) { Fabricate(:chat_message, chat_channel: chat_channel, user: user_2) }

      it_behaves_like "chat_message_deletion" do
        let(:other_user) { user_2 }
        let(:other_user_message) { user_2_message }
      end

      it "allows users to delete their own messages" do
        sign_in(current_user)
        expect {
          delete "/chat/api/channels/#{message.chat_channel_id}/messages/#{message.id}.json"
        }.to change { Chat::Message.count }.by(-1)
        expect(response.status).to eq(200)
      end
    end

    describe "when the owner has lost access to the channel" do
      it "doesn't allow deleting their own message in a private category channel" do
        group = Fabricate(:group)
        group.add(current_user)
        channel = Fabricate(:private_category_channel, group: group)
        message = Fabricate(:chat_message, chat_channel: channel, user: current_user)
        group.remove(current_user)

        sign_in(current_user)

        expect {
          delete "/chat/api/channels/#{message.chat_channel_id}/messages/#{message.id}.json"
        }.not_to change { Chat::Message.count }
        expect(response.status).to eq(403)
      end

      it "doesn't allow deleting their own message after leaving a direct message" do
        other_user = Fabricate(:user)
        channel = Fabricate(:direct_message_channel, users: [current_user, other_user])
        message = Fabricate(:chat_message, chat_channel: channel, user: current_user)
        channel.chatable.direct_message_users.find_by!(user: current_user).destroy!

        sign_in(current_user)

        expect {
          delete "/chat/api/channels/#{message.chat_channel_id}/messages/#{message.id}.json"
        }.not_to change { Chat::Message.count }
        expect(response.status).to eq(403)
      end
    end
  end

  describe "#restore" do
    context "when signed in as a channel member" do
      fab!(:channel, :chat_channel)

      before do
        channel.add(current_user)
        sign_in(current_user)
      end

      context "when current user is silenced" do
        fab!(:recipient, :user)
        fab!(:channel) { Fabricate(:direct_message_channel, users: [current_user, recipient]) }
        fab!(:message) { Fabricate(:chat_message, chat_channel: channel, user: current_user) }

        before do
          message.trash!(current_user)
          UserSilencer.new(current_user).silence
        end

        it "does not restore or publish their self-deleted direct message" do
          publications = nil
          events =
            DiscourseEvent.track_events do
              publications =
                MessageBus.track_publish do
                  put "/chat/api/channels/#{channel.id}/messages/#{message.id}/restore"
                end
            end

          aggregate_failures do
            expect(response).to have_http_status(:forbidden)
            expect(response.parsed_body["errors"]).to include(I18n.t("invalid_access"))
            expect(message.reload).to be_trashed
            expect(events).not_to include(include(event_name: :chat_message_restored))
            expect(publications).to be_empty
          end
        end
      end

      context "when the user no longer has access to a private category channel" do
        fab!(:group)
        fab!(:private_category) { Fabricate(:private_category, group:) }
        fab!(:private_channel) { Fabricate(:chat_channel, chatable: private_category) }
        fab!(:message) do
          Fabricate(:chat_message, chat_channel: private_channel, user: current_user)
        end

        before do
          group.add(current_user)
          private_channel.add(current_user)
          message.trash!(current_user)
          GroupUser.where(group: group, user: current_user).destroy_all
        end

        it "does not restore their own deleted message" do
          put "/chat/api/channels/#{private_channel.id}/messages/#{message.id}/restore"

          expect(response.status).to eq(403)
          expect(message.reload).to be_trashed
        end
      end

      context "when the user is no longer a member of a direct message channel" do
        fab!(:other_user, :user)
        fab!(:third_user, :user)
        fab!(:dm_channel) do
          Fabricate(:direct_message_channel, users: [current_user, other_user, third_user])
        end
        fab!(:message) { Fabricate(:chat_message, chat_channel: dm_channel, user: current_user) }

        before do
          message.trash!(current_user)
          dm_channel.chatable.direct_message_users.find_by!(user: current_user).destroy!
        end

        it "does not restore their own deleted message" do
          put "/chat/api/channels/#{dm_channel.id}/messages/#{message.id}/restore"

          expect(response.status).to eq(403)
          expect(message.reload).to be_trashed
        end
      end

      describe "category posting permissions" do
        fab!(:posting_group, :group)
        fab!(:public_category) do
          Fabricate(:category).tap do |category|
            category.set_permissions(:everyone => :readonly, posting_group => :full)
            category.save!
          end
        end
        fab!(:restricted_channel) { Fabricate(:chat_channel, chatable: public_category) }

        before do
          posting_group.add(current_user)
          restricted_channel.add(current_user)
          sign_in(current_user)
        end

        it "blocks a former posting-group member from creating, editing and restoring" do
          message_to_edit =
            Fabricate(
              :chat_message,
              chat_channel: restricted_channel,
              user: current_user,
              message: "original",
            )
          message_to_restore =
            Fabricate(:chat_message, chat_channel: restricted_channel, user: current_user)
          message_to_restore.trash!(current_user)
          posting_group.remove(current_user)

          expect(restricted_channel.membership_for(current_user)).to be_present

          aggregate_failures do
            expect {
              post "/chat/#{restricted_channel.id}.json", params: { message: "new message" }
            }.not_to change { restricted_channel.chat_messages.count }
            expect(response).to have_http_status(:forbidden)

            put "/chat/api/channels/#{restricted_channel.id}/messages/#{message_to_edit.id}",
                params: {
                  message: "edited",
                }
            expect(response).to have_http_status(:forbidden)
            expect(message_to_edit.reload.message).to eq("original")

            put "/chat/api/channels/#{restricted_channel.id}/messages/#{message_to_restore.id}/restore"
            expect(response).to have_http_status(:forbidden)
            expect(message_to_restore.reload).to be_trashed
          end
        end

        it "lets a moderator who can see the channel delete and restore others' messages" do
          moderator = Fabricate(:moderator)
          posting_group.add(moderator)
          restricted_channel.add(moderator)
          posting_group.remove(moderator)
          sign_in(moderator)

          others_message = Fabricate(:chat_message, chat_channel: restricted_channel)

          delete "/chat/api/channels/#{restricted_channel.id}/messages/#{others_message.id}"
          expect(response).to have_http_status(:success)
          expect(others_message.reload).to be_trashed

          put "/chat/api/channels/#{restricted_channel.id}/messages/#{others_message.id}/restore"
          expect(response).to have_http_status(:success)
          expect(others_message.reload).not_to be_trashed
        end

        it "blocks a moderator who cannot see the channel from deleting or restoring via API" do
          moderator = Fabricate(:moderator)
          hidden_category = Fabricate(:category, read_restricted: true)
          hidden_channel = Fabricate(:chat_channel, chatable: hidden_category)
          message = Fabricate(:chat_message, chat_channel: hidden_channel)
          sign_in(moderator)

          expect(moderator.guardian.can_preview_chat_channel?(hidden_channel)).to eq(false)
          expect(moderator.guardian.can_moderate_chat?(hidden_category)).to eq(true)

          delete "/chat/api/channels/#{hidden_channel.id}/messages/#{message.id}"
          expect(response).to have_http_status(:forbidden)
          expect(message.reload).not_to be_trashed

          put "/chat/api/channels/#{hidden_channel.id}/messages/#{message.id}/restore"
          expect(response).to have_http_status(:forbidden)
          expect(message.reload).not_to be_trashed
        end
      end
    end

    context "with category and direct message channels" do
      fab!(:admin)

      RSpec.shared_examples "chat_message_restoration" do
        it "doesn't allow a user to restore another user's message" do
          another_user = Fabricate(:user)
          message = Fabricate(:chat_message, chat_channel: chat_channel, user: another_user)
          message.trash!(another_user)

          sign_in(current_user)

          put "/chat/api/channels/#{chat_channel.id}/messages/#{message.id}/restore.json"
          expect(response.status).to eq(403)
        end

        it "allows a user to restore their own messages" do
          message = Fabricate(:chat_message, chat_channel: chat_channel, user: current_user)
          message.trash!(current_user)

          sign_in(current_user)

          put "/chat/api/channels/#{chat_channel.id}/messages/#{message.id}/restore.json"
          expect(response.status).to eq(200)
          expect(message.reload.deleted_at).to be_nil
        end

        it "allows admin to restore others' messages" do
          message = Fabricate(:chat_message, chat_channel: chat_channel, user: current_user)
          message.trash!(current_user)

          sign_in(admin)

          put "/chat/api/channels/#{chat_channel.id}/messages/#{message.id}/restore.json"
          expect(response.status).to eq(200)
          expect(message.reload.deleted_at).to be_nil
        end

        it "does not allow message restore when channel is read_only" do
          message = Fabricate(:chat_message, chat_channel: chat_channel, user: current_user)
          message.trash!(current_user)

          sign_in(current_user)

          chat_channel.update!(status: :read_only)

          put "/chat/api/channels/#{chat_channel.id}/messages/#{message.id}/restore.json"
          expect(response.status).to eq(403)
          expect(message.reload.deleted_at).not_to be_nil

          sign_in(admin)
          put "/chat/api/channels/#{chat_channel.id}/messages/#{message.id}/restore.json"
          expect(response.status).to eq(403)
        end

        it "only allows admin to restore when channel is closed" do
          message = Fabricate(:chat_message, chat_channel: chat_channel, user: current_user)
          message.trash!(current_user)

          sign_in(admin)

          chat_channel.update!(status: :read_only)

          put "/chat/api/channels/#{chat_channel.id}/messages/#{message.id}/restore.json"
          expect(response.status).to eq(403)
          expect(message.reload.deleted_at).not_to be_nil

          chat_channel.update!(status: :closed)
          put "/chat/api/channels/#{chat_channel.id}/messages/#{message.id}/restore.json"
          expect(response.status).to eq(200)
          expect(message.reload.deleted_at).to be_nil
        end
      end

      fab!(:another_user, :user)

      describe "for category" do
        fab!(:category)
        fab!(:chat_channel) { Fabricate(:category_channel, chatable: category) }

        it_behaves_like "chat_message_restoration"

        it "doesn't allow a regular user to restore their own message deleted by staff" do
          message = Fabricate(:chat_message, chat_channel: chat_channel, user: current_user)
          message.trash!(admin)

          sign_in(current_user)

          put "/chat/api/channels/#{chat_channel.id}/messages/#{message.id}/restore.json"
          expect(response.status).to eq(403)
          expect(message.reload.deleted_at).not_to be_nil
        end
      end

      describe "for dm channel" do
        fab!(:user_2, :user)
        fab!(:chat_channel) do
          Fabricate(:direct_message_channel, users: [current_user, another_user])
        end

        it_behaves_like "chat_message_restoration"
      end
    end
  end

  describe "#bulk_destroy" do
    fab!(:channel, :chat_channel)
    fab!(:other_user, :user)
    fab!(:message_1) { Fabricate(:chat_message, chat_channel: channel, user: other_user) }
    fab!(:message_2) { Fabricate(:chat_message, chat_channel: channel, user: other_user) }

    before do
      channel.add(current_user)
      sign_in(current_user)
    end

    it "keeps remaining pins readable for another DM participant after bulk deletion" do
      SiteSetting.chat_pinned_messages = true
      SiteSetting.direct_message_enabled_groups = Group::AUTO_GROUPS[:everyone]
      dm = Fabricate(:direct_message_channel, users: [current_user, other_user])
      removed = Fabricate(:chat_message, chat_channel: dm, user: current_user)
      retained = Fabricate(:chat_message, chat_channel: dm, user: other_user)
      [removed, retained].each do |message|
        Fabricate(:chat_pinned_message, chat_channel: dm, chat_message: message)
      end

      delete "/chat/api/channels/#{dm.id}/messages", params: { message_ids: [removed.id] }

      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to eq("OK")

      sign_in(other_user)
      get "/chat/api/channels/#{dm.id}/pins"

      expect(response.status).to eq(200)
      expect(response.parsed_body["pinned_messages"].pluck("chat_message_id")).to eq([retained.id])
      expect(dm.pinned_messages.count).to eq(1)
    end

    context "when user is staff" do
      fab!(:current_user, :admin)

      it "deletes the messages" do
        delete "/chat/api/channels/#{channel.id}/messages",
               params: {
                 message_ids: [message_1.id, message_2.id],
               }

        expect(response.status).to eq(200)
        expect(Chat::Message.where(id: [message_1.id, message_2.id])).to be_empty
      end
    end

    context "when user can't delete the messages" do
      it "returns a generic permission error" do
        delete "/chat/api/channels/#{channel.id}/messages",
               params: {
                 message_ids: [message_1.id, message_2.id],
               }

        expect(response.status).to eq(403)
        expect(response.parsed_body["errors"]).to include(I18n.t("invalid_access"))
        expect(Chat::Message.where(id: [message_1.id, message_2.id]).count).to eq(2)
      end
    end
  end

  describe "#update" do
    fab!(:channel, :chat_channel)

    before do
      channel.add(current_user)
      sign_in(current_user)
    end

    context "when message is updated" do
      fab!(:message_1) { Fabricate(:chat_message, chat_channel: channel, user: current_user) }
      it "updates the message" do
        put "/chat/api/channels/#{channel.id}/messages/#{message_1.id}",
            params: {
              message: "abcdefg",
            }

        expect(response.status).to eq(200)
        expect(message_1.reload.message).to eq("abcdefg")
      end

      context "when params are invalid" do
        it "returns a 400" do
          put "/chat/api/channels/#{channel.id}/messages/#{message_1.id}"

          expect(response.status).to eq(400)
        end
      end

      context "when message is too long" do
        it "does not change the message" do
          original_message = message_1.message

          put "/chat/api/channels/#{channel.id}/messages/#{message_1.id}",
              params: {
                message: "a" * 25_000,
              }

          expect(response.status).to eq(400)
          expect(response.parsed_body["errors"]).to eq(
            [
              "Message is too long (maximum is #{SiteSetting.chat_maximum_message_length} characters)",
            ],
          )
          expect(message_1.reload.message).to eq(original_message)
        end
      end

      context "when user is not part of the channel" do
        before { channel.membership_for(current_user).destroy! }

        it "returns a 404" do
          put "/chat/api/channels/#{channel.id}/messages/#{message_1.id}",
              params: {
                message: "abcdefg",
              }

          expect(response.status).to eq(404)
        end
      end

      context "when user is not the author" do
        fab!(:message_1) { Fabricate(:chat_message, chat_channel: channel) }

        it "returns a 403" do
          put "/chat/api/channels/#{channel.id}/messages/#{message_1.id}",
              params: {
                message: "abcdefg",
              }

          expect(response.status).to eq(403)
          expect(response.parsed_body["errors"]).to include(I18n.t("invalid_access"))
        end
      end

      context "when current user is silenced" do
        before { UserSilencer.new(current_user).silence }

        it "returns a 403" do
          put "/chat/api/channels/#{channel.id}/messages/#{message_1.id}",
              params: {
                message: "abcdefg",
              }

          expect(response.status).to eq(403)
        end
      end

      context "when the channel is closed" do
        before { channel.closed!(Discourse.system_user) }

        it "returns an actionable error message" do
          put "/chat/api/channels/#{channel.id}/messages/#{message_1.id}",
              params: {
                message: "abcdefg",
              }

          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to contain_exactly(
            I18n.t("chat.errors.channel_modify_message_disallowed.closed"),
          )
          expect(message_1.reload.message).not_to eq("abcdefg")
        end

        context "when the user is not the author" do
          fab!(:message_1) { Fabricate(:chat_message, chat_channel: channel) }

          it "returns a 403" do
            put "/chat/api/channels/#{channel.id}/messages/#{message_1.id}",
                params: {
                  message: "abcdefg",
                }

            expect(response.status).to eq(403)
            expect(response.parsed_body["errors"]).to include(I18n.t("invalid_access"))
          end
        end
      end

      context "when the user no longer has access to a private category channel" do
        fab!(:group)
        fab!(:private_category) { Fabricate(:private_category, group:) }
        fab!(:private_channel) { Fabricate(:chat_channel, chatable: private_category) }
        fab!(:message) do
          Fabricate(
            :chat_message,
            chat_channel: private_channel,
            user: current_user,
            message: "original message",
          )
        end

        before do
          group.add(current_user)
          private_channel.add(current_user)
          GroupUser.where(group:, user: current_user).destroy_all
        end

        it "does not update their own message" do
          put "/chat/api/channels/#{private_channel.id}/messages/#{message.id}",
              params: {
                message: "edited message",
              }

          expect(response).to have_http_status(:forbidden)
          expect(response.parsed_body["errors"]).to include(I18n.t("invalid_access"))
          expect(message.reload.message).to eq("original message")
        end
      end

      context "when message belongs to a different channel" do
        fab!(:other_channel, :category_channel)
        fab!(:other_message) { Fabricate(:chat_message, chat_channel: other_channel) }

        it "returns a 404" do
          put "/chat/api/channels/#{channel.id}/messages/#{other_message.id}",
              params: {
                message: "probe",
              }

          # Without channel_id scoping, the service finds the message in the
          # wrong channel and returns a non-404 status, leaking its existence
          expect(response.status).to eq(404)
        end
      end
    end
  end
end
