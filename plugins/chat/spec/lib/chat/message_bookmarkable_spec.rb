# frozen_string_literal: true

describe Chat::MessageBookmarkable do
  subject(:registered_bookmarkable) { RegisteredBookmarkable.new(described_class) }

  fab!(:chatters, :group)
  fab!(:user) { Fabricate(:user, group_ids: [chatters.id]) }
  fab!(:other_category) { Fabricate(:private_category, group: Fabricate(:group)) }
  fab!(:category_channel) { Fabricate(:category_channel, chatable: other_category) }
  fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }
  fab!(:channel, :category_channel)
  fab!(:direct_message)
  fab!(:direct_message_channel) { Fabricate(:direct_message_channel, chatable: direct_message) }

  fab!(:message1) { Fabricate(:chat_message, chat_channel: channel) }
  fab!(:message2) { Fabricate(:chat_message, chat_channel: channel) }

  let(:guardian) { Guardian.new(user) }

  before do
    register_test_bookmarkable(described_class)
    Chat::UserChatChannelMembership.create(chat_channel: channel, user: user, following: true)
    SiteSetting.chat_allowed_groups = chatters
  end

  after { DiscoursePluginRegistry.reset_register!(:bookmarkables) }

  let!(:bookmark1) do
    Fabricate(:bookmark, user: user, bookmarkable: message1, name: "something i gotta do")
  end
  let!(:bookmark2) { Fabricate(:bookmark, user: user, bookmarkable: message2) }

  fab!(:bookmark3, :bookmark)

  describe "#perform_list_query" do
    it "returns all the user's bookmarks" do
      expect(registered_bookmarkable.perform_list_query(user, guardian).map(&:id)).to match_array(
        [bookmark1.id, bookmark2.id],
      )
    end

    it "does not return bookmarks for messages inside category chat channels the user cannot access" do
      channel.update(chatable: other_category)
      expect(registered_bookmarkable.perform_list_query(user, guardian)).to eq(nil)
      other_category.groups.last.add(user)
      bookmark1.reload
      user.reload
      guardian = Guardian.new(user)
      expect(registered_bookmarkable.perform_list_query(user, guardian).map(&:id)).to match_array(
        [bookmark1.id, bookmark2.id],
      )
    end

    it "does not return bookmarks for messages inside direct message chat channels the user cannot access" do
      channel.update(chatable: direct_message)
      expect(registered_bookmarkable.perform_list_query(user, guardian)).to eq(nil)
      Chat::DirectMessageUser.create(user: user, direct_message: direct_message)
      bookmark1.reload
      user.reload
      guardian = Guardian.new(user)
      expect(registered_bookmarkable.perform_list_query(user, guardian).map(&:id)).to match_array(
        [bookmark1.id, bookmark2.id],
      )
    end

    it "does not return bookmarks for deleted messages" do
      message1.trash!
      guardian = Guardian.new(user)
      expect(registered_bookmarkable.perform_list_query(user, guardian).map(&:id)).to match_array(
        [bookmark2.id],
      )
    end

    context "when the message is a reply whose thread original message was trashed" do
      fab!(:threading_channel) { Fabricate(:category_channel, threading_enabled: true) }
      fab!(:original_message) { Fabricate(:chat_message, chat_channel: threading_channel) }
      fab!(:thread) do
        Fabricate(:chat_thread, channel: threading_channel, original_message: original_message)
      end
      fab!(:reply) { Fabricate(:chat_message, chat_channel: threading_channel, thread: thread) }

      before { original_message.trash! }

      it "returns and preloads the bookmark for staff" do
        admin = Fabricate(:admin)
        threading_channel.add(admin)
        admin_bookmark = Fabricate(:bookmark, user: admin, bookmarkable: reply)

        results = BookmarkQuery.new(user: admin).list_all
        found = results.find { |bookmark| bookmark.id == admin_bookmark.id }
        expect(found).to be_present
        expect(found.bookmarkable).to eq(reply)
      end

      it "does not return the bookmark for regular users" do
        threading_channel.add(user)
        user_bookmark = Fabricate(:bookmark, user: user, bookmarkable: reply)

        expect(
          registered_bookmarkable.perform_list_query(user, Guardian.new(user)).map(&:id),
        ).not_to include(user_bookmark.id)
      end

      it "handles direct visibility and reminders without error for regular users and staff" do
        admin = Fabricate(:admin)
        threading_channel.add(admin)
        threading_channel.add(user)

        admin_bookmark =
          BookmarkManager.new(admin).create_for(
            bookmarkable_id: reply.id,
            bookmarkable_type: Chat::Message.polymorphic_name,
            reminder_at: 1.day.from_now,
          )
        expect(admin_bookmark).to be_persisted
        admin_bookmark.reload
        expect(registered_bookmarkable.can_see?(admin.guardian, admin_bookmark)).to eq(true)
        expect(registered_bookmarkable.can_send_reminder?(admin_bookmark)).to eq(true)
        expect(registered_bookmarkable.visible_scope(admin.guardian).pluck(:id)).to include(
          reply.id,
        )
        expect(registered_bookmarkable.visible_scope(user.guardian).pluck(:id)).not_to include(
          reply.id,
        )

        expect {
          BookmarkManager.new(user).create_for(
            bookmarkable_id: reply.id,
            bookmarkable_type: Chat::Message.polymorphic_name,
          )
        }.to raise_error(Discourse::InvalidAccess)

        user_bookmark =
          Fabricate(:bookmark, user: user, bookmarkable: reply, reminder_at: 1.day.from_now)
        user_bookmark.reload
        expect(registered_bookmarkable.can_see?(user.guardian, user_bookmark)).to eq(false)
        expect(registered_bookmarkable.can_see_bookmarkable?(user.guardian, nil)).to eq(false)
        expect(registered_bookmarkable.can_send_reminder?(user_bookmark)).to eq(false)

        threading_channel.trash!(admin)
        admin_bookmark.reload
        expect(registered_bookmarkable.can_see?(admin.guardian, admin_bookmark)).to eq(false)
        expect(registered_bookmarkable.can_send_reminder?(admin_bookmark)).to eq(false)
      end

      it "lists and exposes bookmarks in visible_scope for category group moderators" do
        SiteSetting.enable_category_group_moderation = true
        group = Fabricate(:group)
        category_mod = Fabricate(:user)
        group.add(category_mod)
        threading_channel.chatable.category_moderation_groups.create!(group: group)
        threading_channel.add(category_mod)

        mod_bookmark =
          BookmarkManager.new(category_mod).create_for(
            bookmarkable_id: reply.id,
            bookmarkable_type: Chat::Message.polymorphic_name,
          )
        expect(mod_bookmark).to be_persisted
        expect(BookmarkQuery.new(user: category_mod).list_all.map(&:id)).to include(mod_bookmark.id)
        expect(registered_bookmarkable.visible_scope(category_mod.guardian).pluck(:id)).to include(
          reply.id,
        )
      end
    end
  end

  describe "#perform_search_query" do
    before { SearchIndexer.enable }

    it "returns bookmarks that match by name" do
      ts_query = Search.ts_query(term: "gotta", ts_config: "simple")
      expect(
        registered_bookmarkable.perform_search_query(
          registered_bookmarkable.perform_list_query(user, guardian),
          "%gotta%",
          ts_query,
        ).map(&:id),
      ).to match_array([bookmark1.id])
    end

    it "returns bookmarks that match by chat message message content" do
      message2.update(message: "some good soup")

      ts_query = Search.ts_query(term: "good soup", ts_config: "simple")
      expect(
        registered_bookmarkable.perform_search_query(
          registered_bookmarkable.perform_list_query(user, guardian),
          "%good soup%",
          ts_query,
        ).map(&:id),
      ).to match_array([bookmark2.id])

      ts_query = Search.ts_query(term: "blah", ts_config: "simple")
      expect(
        registered_bookmarkable.perform_search_query(
          registered_bookmarkable.perform_list_query(user, guardian),
          "%blah%",
          ts_query,
        ).map(&:id),
      ).to eq([])
    end
  end

  describe "#can_send_reminder?" do
    it "cannot send the reminder if the message or channel is deleted" do
      expect(registered_bookmarkable.can_send_reminder?(bookmark1)).to eq(true)
      bookmark1.bookmarkable.trash!
      bookmark1.reload
      expect(registered_bookmarkable.can_send_reminder?(bookmark1)).to eq(false)
      Chat::Message.with_deleted.find_by(id: bookmark1.bookmarkable_id).recover!
      bookmark1.reload
      bookmark1.bookmarkable.chat_channel.trash!
      bookmark1.reload
      expect(registered_bookmarkable.can_send_reminder?(bookmark1)).to eq(false)
    end

    it "cannot send reminder if the user cannot access the channel" do
      expect(registered_bookmarkable.can_send_reminder?(bookmark1)).to eq(true)
      bookmark1.bookmarkable.update!(chat_channel: Fabricate(:private_category_channel))
      bookmark1.reload
      expect(registered_bookmarkable.can_send_reminder?(bookmark1)).to eq(false)
    end
  end

  describe "#reminder_handler" do
    it "creates a notification for the user with the correct details" do
      expect { registered_bookmarkable.send_reminder_notification(bookmark1) }.to change {
        Notification.count
      }.by(1)
      notification = user.notifications.last
      expect(notification.notification_type).to eq(Notification.types[:bookmark_reminder])
      expect(notification.data).to eq(
        {
          title:
            I18n.t(
              "chat.bookmarkable.notification_title_channel",
              channel_name: bookmark1.bookmarkable.chat_channel.title(bookmark1.user),
            ),
          bookmarkable_url: bookmark1.bookmarkable.url,
          display_username: bookmark1.user.username,
          bookmark_name: bookmark1.name,
          bookmark_id: bookmark1.id,
          bookmarkable_type: bookmark1.bookmarkable_type,
          bookmarkable_id: bookmark1.bookmarkable_id,
        }.to_json,
      )
    end

    it "returns the correct notification title for direct messages" do
      message = Fabricate(:chat_message, chat_channel: direct_message_channel)
      bookmark = Fabricate(:bookmark, user: user, bookmarkable: message)

      expect { registered_bookmarkable.send_reminder_notification(bookmark) }.to change {
        Notification.count
      }.by(1)
      notification = user.notifications.last
      expect(notification.notification_type).to eq(Notification.types[:bookmark_reminder])

      expect(notification.data).to eq(
        {
          title:
            I18n.t(
              "chat.bookmarkable.notification_title_direct_message",
              channel_name: direct_message_channel.title(user),
            ),
          bookmarkable_url: bookmark.bookmarkable.url,
          display_username: bookmark.user.username,
          bookmark_name: bookmark.name,
          bookmark_id: bookmark.id,
          bookmarkable_type: bookmark.bookmarkable_type,
          bookmarkable_id: bookmark.bookmarkable_id,
        }.to_json,
      )
    end
  end

  describe "#can_see?" do
    it "returns false if the chat message is in a channel the user cannot see" do
      expect(registered_bookmarkable.can_see?(guardian, bookmark1)).to eq(true)
      bookmark1.bookmarkable.chat_channel.update!(chatable: private_category)
      expect(registered_bookmarkable.can_see?(guardian, bookmark1)).to eq(false)
      private_category.groups.last.add(user)
      bookmark1.reload
      user.reload
      guardian = Guardian.new(user)
      expect(registered_bookmarkable.can_see?(guardian, bookmark1)).to eq(true)
    end
  end

  describe "#validate_before_create" do
    it "raises InvalidAccess if the user cannot see the chat channel" do
      expect {
        registered_bookmarkable.validate_before_create(guardian, bookmark1.bookmarkable)
      }.not_to raise_error
      bookmark1.bookmarkable.chat_channel.update!(chatable: private_category)
      expect {
        registered_bookmarkable.validate_before_create(guardian, bookmark1.bookmarkable)
      }.to raise_error(Discourse::InvalidAccess)
      private_category.groups.last.add(user)
      bookmark1.reload
      user.reload
      guardian = Guardian.new(user)
      expect {
        registered_bookmarkable.validate_before_create(guardian, bookmark1.bookmarkable)
      }.not_to raise_error
    end

    it "raises InvalidAccess if the chat message is deleted" do
      expect {
        registered_bookmarkable.validate_before_create(guardian, bookmark1.bookmarkable)
      }.not_to raise_error
      bookmark1.bookmarkable.trash!
      bookmark1.reload
      expect {
        registered_bookmarkable.validate_before_create(guardian, bookmark1.bookmarkable)
      }.to raise_error(Discourse::InvalidAccess)
    end
  end

  describe "#cleanup_deleted" do
    it "deletes bookmarks for chat messages deleted more than 3 days ago" do
      bookmark_post = Fabricate(:bookmark, bookmarkable: Fabricate(:post))
      bookmark1.bookmarkable.trash!
      bookmark1.bookmarkable.update!(deleted_at: 4.days.ago)
      registered_bookmarkable.cleanup_deleted
      expect(Bookmark.exists?(id: bookmark1.id)).to eq(false)
      expect(Bookmark.exists?(id: bookmark2.id)).to eq(true)
      expect(Bookmark.exists?(id: bookmark_post.id)).to eq(true)
    end
  end
end
