# frozen_string_literal: true

describe Chat do
  before do
    SiteSetting.clean_up_uploads = true
    SiteSetting.clean_orphan_uploads_grace_period_hours = 1
    Jobs::CleanUpUploads.new.reset_last_cleanup!
    SiteSetting.chat_enabled = true
  end

  describe "register_upload_unused" do
    fab!(:chat_channel) { Fabricate(:chat_channel, chatable: Fabricate(:category)) }
    fab!(:user)
    fab!(:upload) { Fabricate(:upload, user: user, created_at: 1.month.ago) }
    fab!(:unused_upload) { Fabricate(:upload, user: user, created_at: 1.month.ago) }

    let!(:chat_message) do
      Fabricate(
        :chat_message,
        chat_channel: chat_channel,
        user: user,
        message: "Hello world!",
        uploads: [upload],
      )
    end

    it "marks uploads with reference to ChatMessage via UploadReference in use" do
      unused_upload

      expect { Jobs::CleanUpUploads.new.execute({}) }.to change { Upload.count }.by(-1)
      expect(Upload.exists?(id: upload.id)).to eq(true)
      expect(Upload.exists?(id: unused_upload.id)).to eq(false)
    end
  end

  describe "register_upload_in_use" do
    fab!(:chat_channel) { Fabricate(:chat_channel, chatable: Fabricate(:category)) }
    fab!(:user)
    fab!(:message_upload) { Fabricate(:upload, user: user, created_at: 1.month.ago) }
    fab!(:draft_upload) { Fabricate(:upload, user: user, created_at: 1.month.ago) }
    fab!(:unused_upload) { Fabricate(:upload, user: user, created_at: 1.month.ago) }

    let!(:chat_message) do
      Fabricate(
        :chat_message,
        chat_channel: chat_channel,
        user: user,
        message: "Hello world! #{message_upload.sha1}",
      )
    end
    let!(:draft_message) do
      Chat::Draft.create!(
        user: user,
        chat_channel: chat_channel,
        data:
          "{\"value\":\"hello world \",\"uploads\":[\"#{draft_upload.sha1}\"],\"replyToMsg\":null}",
      )
    end

    it "marks uploads with reference to ChatMessage via UploadReference in use" do
      draft_upload
      unused_upload

      expect { Jobs::CleanUpUploads.new.execute({}) }.to change { Upload.count }.by(-1)
      expect(Upload.exists?(id: message_upload.id)).to eq(true)
      expect(Upload.exists?(id: draft_upload.id)).to eq(true)
      expect(Upload.exists?(id: unused_upload.id)).to eq(false)
    end

    it "marks uploads tracked as hotlinked media in use, even while unreferenced" do
      hotlinked_upload = Fabricate(:upload, user: user, created_at: 1.month.ago)
      Chat::MessageHotlinkedMedia.create!(
        chat_message: chat_message,
        url: "//example.com/image.png",
        status: :downloaded,
        upload: hotlinked_upload,
      )

      Jobs::CleanUpUploads.new.execute({})

      expect(Upload.exists?(id: hotlinked_upload.id)).to eq(true)
    end
  end

  describe "user card serializer extension #can_chat_user" do
    fab!(:target_user, :user)
    fab!(:user)
    let!(:guardian) { Guardian.new(user) }
    let(:serializer) { UserCardSerializer.new(target_user, scope: guardian) }

    fab!(:group)

    context "when chat enabled" do
      before { SiteSetting.chat_enabled = true }

      it "returns true if the target user and the guardian user is in the Chat.allowed_group_ids" do
        SiteSetting.chat_allowed_groups = group.id
        SiteSetting.direct_message_enabled_groups = group.id
        GroupUser.create(user: target_user, group: group)
        GroupUser.create(user: user, group: group)
        expect(serializer.can_chat_user).to eq(true)
      end

      it "returns false if the target user but not the guardian user is in the Chat.allowed_group_ids" do
        SiteSetting.chat_allowed_groups = group.id
        GroupUser.create(user: target_user, group: group)
        expect(serializer.can_chat_user).to eq(false)
      end

      it "returns false if the guardian user but not the target user is in the Chat.allowed_group_ids" do
        SiteSetting.chat_allowed_groups = group.id
        GroupUser.create(user: user, group: group)
        expect(serializer.can_chat_user).to eq(false)
      end

      context "when guardian user is same as target user" do
        let!(:guardian) { Guardian.new(target_user) }

        it "returns false" do
          expect(serializer.can_chat_user).to eq(false)
        end
      end

      context "when guardian user is anon" do
        let!(:guardian) { Guardian.new }

        it "returns false" do
          expect(serializer.can_chat_user).to eq(false)
        end
      end

      context "when both users are in Chat.allowed_group_ids" do
        before do
          SiteSetting.chat_allowed_groups = group.id
          SiteSetting.direct_message_enabled_groups = group.id
          GroupUser.create(user: target_user, group: group)
          GroupUser.create(user: user, group: group)
        end

        it "returns true when both users are valid" do
          expect(serializer.can_chat_user).to eq(true)
        end

        it "returns false if current user has chat disabled" do
          user.user_option.update!(chat_enabled: false)
          expect(serializer.can_chat_user).to eq(false)
        end

        it "returns false if target user has chat disabled" do
          target_user.user_option.update!(chat_enabled: false)
          expect(serializer.can_chat_user).to eq(false)
        end

        it "returns false if user is not in dm allowed group" do
          SiteSetting.direct_message_enabled_groups = 3
          expect(serializer.can_chat_user).to eq(false)
        end

        it "returns false if target user has disabled private messages" do
          target_user.user_option.update!(allow_private_messages: false)
          expect(serializer.can_chat_user).to eq(false)
        end

        it "returns true even when user is not in personal_message_enabled_groups" do
          SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:staff]
          expect(serializer.can_chat_user).to eq(true)
        end
      end
    end

    context "when chat not enabled" do
      before { SiteSetting.chat_enabled = false }

      it "returns false" do
        expect(serializer.can_chat_user).to eq(false)
      end
    end
  end

  describe "auto-joining users to a channel" do
    fab!(:chatters_group, :group)
    fab!(:user) { Fabricate(:user, last_seen_at: 15.minutes.ago, trust_level: 1) }
    let!(:channel) { Fabricate(:category_channel, auto_join_users: true, chatable: category) }

    before { Jobs.run_immediately! }

    def assert_user_following_state(user, channel, following:)
      membership = Chat::UserChatChannelMembership.find_by(user: user, chat_channel: channel)

      following ? (expect(membership.following).to eq(true)) : (expect(membership).to be_nil)
    end

    describe "when a user is added to a group with access to a channel through a category" do
      let!(:category) { Fabricate(:private_category, group: chatters_group) }

      it "joins the user to the channel if auto-join is enabled" do
        chatters_group.add(user)

        assert_user_following_state(user, channel, following: true)
      end

      it "does nothing if auto-join is disabled" do
        channel.update!(auto_join_users: false)

        assert_user_following_state(user, channel, following: false)
      end

      it "skips auto-join queries for ineligible users" do
        unseen_user = Fabricate(:user, last_seen_at: nil, trust_level: 1)
        inactive_user = Fabricate(:user, active: false, last_seen_at: 5.minutes.ago, trust_level: 1)
        staged_user = Fabricate(:staged, last_seen_at: 5.minutes.ago, trust_level: 1)
        stale_user = Fabricate(:user, last_seen_at: 31.days.ago, trust_level: 1)
        suspended_user =
          Fabricate(:user, last_seen_at: 5.minutes.ago, suspended_till: 1.day.from_now)
        silenced_user = Fabricate(:user, last_seen_at: 5.minutes.ago, silenced_till: 1.day.from_now)

        [
          unseen_user,
          inactive_user,
          staged_user,
          stale_user,
          suspended_user,
          silenced_user,
        ].each do |ineligible_user|
          queries = track_sql_queries { chatters_group.add(ineligible_user) }
          expect(queries.grep(/user_chat_channel_memberships/)).to be_empty
          assert_user_following_state(ineligible_user, channel, following: false)
        end
      end

      it "caches and invalidates auto-join category channel existence across save, trash, recover, and destroy" do
        channel.update!(auto_join_users: false)
        expect(Chat::Channel.has_auto_join_category_channels?).to eq(false)

        repeat_queries =
          track_sql_queries { expect(Chat::Channel.has_auto_join_category_channels?).to eq(false) }
        expect(repeat_queries.grep(/chat_channels/)).to be_empty

        channel.update!(auto_join_users: true)
        expect(Chat::Channel.has_auto_join_category_channels?).to eq(true)

        channel.trash!
        expect(Chat::Channel.has_auto_join_category_channels?).to eq(false)

        channel.recover!
        expect(Chat::Channel.has_auto_join_category_channels?).to eq(true)

        channel.destroy!
        expect(Chat::Channel.has_auto_join_category_channels?).to eq(false)
      end

      it "does not poison the auto-join cache on transaction rollback and clears on restore_complete" do
        channel.update!(auto_join_users: false)
        Chat::Channel.clear_local_auto_join_cache!

        ActiveRecord::Base.transaction(requires_new: true) do
          Fabricate(:category_channel, auto_join_users: true, chatable: Fabricate(:category))
          expect(Chat::Channel.has_auto_join_category_channels?).to eq(true)
          raise ActiveRecord::Rollback
        end

        expect(Chat::Channel.has_auto_join_category_channels?).to eq(false)

        DB.exec("UPDATE chat_channels SET auto_join_users = TRUE WHERE id = :id", id: channel.id)
        expect(Chat::Channel.has_auto_join_category_channels?).to eq(false)

        DiscourseEvent.trigger(:restore_complete)
        expect(Chat::Channel.has_auto_join_category_channels?).to eq(true)

        channel.reload
        channel.auto_join_users = false
        channel.trash!
        expect(Chat::Channel.has_auto_join_category_channels?).to eq(false)

        channel.recover!
        expect(Chat::Channel.has_auto_join_category_channels?).to eq(true)
      end
    end

    describe "when a user is created" do
      fab!(:category)
      let(:user) { Fabricate(:user, last_seen_at: nil, first_seen_at: nil, trust_level: 1) }

      it "queues a job to auto-join the user the first time they log in" do
        user.update_last_seen!

        assert_user_following_state(user, channel, following: true)
      end

      it "does nothing if auto-join is disabled" do
        channel.update!(auto_join_users: false)

        user.update_last_seen!

        assert_user_following_state(user, channel, following: false)
      end
    end

    describe "when category permissions change" do
      fab!(:category)

      let(:chatters_group_permission) do
        { chatters_group.name => CategoryGroup.permission_types[:full] }
      end

      describe "given permissions to a new group" do
        it "adds the user to the channel" do
          chatters_group.add(user)

          category.update!(permissions: chatters_group_permission)

          assert_user_following_state(user, channel, following: true)
        end

        it "does nothing if there is no channel for the category" do
          another_category = Fabricate(:category)

          another_category.update!(permissions: chatters_group_permission)

          assert_user_following_state(user, channel, following: false)
        end
      end
    end
  end

  describe "secure uploads compatibility" do
    fab!(:user)

    it "disables chat uploads if secure uploads changes from disabled to enabled" do
      enable_secure_uploads
      expect(SiteSetting.chat_allow_uploads).to eq(false)
      last_history = UserHistory.last
      expect(last_history.action).to eq(UserHistory.actions[:change_site_setting])
      expect(last_history.previous_value).to eq("true")
      expect(last_history.new_value).to eq("false")
      expect(last_history.subject).to eq("chat_allow_uploads")
      expect(last_history.context).to eq("Disabled because secure_uploads is enabled")
    end

    context "when the global setting allow_unsecure_chat_uploads is true" do
      fab!(:filename) { "small.pdf" }
      fab!(:file) { file_from_fixtures(filename, "pdf") }

      before { global_setting :allow_unsecure_chat_uploads, true }

      it "does not disable chat uploads" do
        expect { enable_secure_uploads }.not_to change { UserHistory.count }
        expect(SiteSetting.chat_allow_uploads).to eq(true)
      end

      it "does not mark chat uploads as secure" do
        filename = "small.pdf"
        file = file_from_fixtures(filename, "pdf")

        enable_secure_uploads
        upload = UploadCreator.new(file, filename, type: "chat-composer").create_for(user.id)
        expect(upload.secure).to eq(false)
      end

      context "when login_required is true" do
        before { SiteSetting.login_required = true }

        it "does not mark chat uploads as secure" do
          enable_secure_uploads
          upload = UploadCreator.new(file, filename, type: "chat-composer").create_for(user.id)
          expect(upload.secure).to eq(false)
        end
      end
    end
  end

  describe "current_user_serializer#has_joinable_public_channels" do
    before do
      SiteSetting.chat_enabled = true
      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    end

    fab!(:user)
    let(:serializer) { CurrentUserSerializer.new(user, scope: Guardian.new(user)) }

    context "when no channels exist" do
      it "returns false" do
        expect(serializer.has_joinable_public_channels).to eq(false)
      end
    end

    context "when no joinable channel exist" do
      fab!(:channel, :chat_channel)

      before do
        Fabricate(:user_chat_channel_membership, user: user, chat_channel: channel, following: true)
      end

      it "returns false" do
        expect(serializer.has_joinable_public_channels).to eq(false)
      end
    end

    context "when no public channel exist" do
      fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }
      fab!(:private_channel) { Fabricate(:chat_channel, chatable: private_category) }

      it "returns false" do
        expect(serializer.has_joinable_public_channels).to eq(false)
      end
    end

    context "when a joinable channel exists" do
      fab!(:channel, :chat_channel)

      it "returns true" do
        expect(serializer.has_joinable_public_channels).to eq(true)
      end
    end
  end

  describe "Deleting posts while deleting a user" do
    fab!(:user)

    it "queues a job to also delete chat messages" do
      deletion_opts = { delete_posts: true }

      expect { UserDestroyer.new(Discourse.system_user).destroy(user, deletion_opts) }.to change(
        Jobs::Chat::DeleteUserMessages.jobs,
        :size,
      ).by(1)
    end
  end

  describe "when using topic tags changed trigger automation" do
    describe "with the send message script" do
      fab!(:automation_1) do
        Fabricate(
          :automation,
          trigger: DiscourseAutomation::Triggers::TOPIC_TAGS_CHANGED,
          script: :send_chat_message,
        )
      end
      fab!(:tag_1, :tag)
      fab!(:user_1, :admin)
      fab!(:topic_1, :topic)
      fab!(:channel_1, :chat_channel)

      before do
        SiteSetting.discourse_automation_enabled = true
        SiteSetting.tagging_enabled = true

        automation_1.upsert_field!(
          "watching_tags",
          "tags",
          { value: [tag_1.name] },
          target: "trigger",
        )
        automation_1.upsert_field!(
          "chat_channel_id",
          "text",
          { value: channel_1.id },
          target: "script",
        )
        automation_1.upsert_field!(
          "message",
          "message",
          { value: "[{{topic_title}}]({{topic_url}})" },
          target: "script",
        )
      end

      it "sends the message" do
        DiscourseTagging.tag_topic_by_names(topic_1, Guardian.new(user_1), [tag_1.name])

        expect(channel_1.chat_messages.last.message).to eq(
          "[#{topic_1.title}](#{topic_1.relative_url})",
        )
      end
    end
  end

  describe "when using post_edited_created trigger automation" do
    describe "with the send message script" do
      fab!(:automation_1) do
        Fabricate(
          :automation,
          trigger: DiscourseAutomation::Triggers::POST_CREATED_EDITED,
          script: :send_chat_message,
        )
      end
      fab!(:user_1, :admin)
      fab!(:channel_1, :chat_channel)

      before do
        SiteSetting.discourse_automation_enabled = true

        automation_1.upsert_field!(
          "chat_channel_id",
          "text",
          { value: channel_1.id },
          target: "script",
        )
        automation_1.upsert_field!(
          "message",
          "message",
          { value: "[{{topic_title}}]({{topic_url}})\n{{post_quote}}" },
          target: "script",
        )
      end

      it "sends the message" do
        post = PostCreator.create(user_1, { title: "hello world topic", raw: "my name is fred" })

        expect(channel_1.chat_messages.last.message).to eq(
          "[#{post.topic.title}](#{post.topic.relative_url})\n[quote=#{post.username}, post:#{post.post_number}, topic:#{post.topic_id}]\nmy name is fred\n[/quote]",
        )
      end
    end
  end

  describe "chat-reply presence channel audience" do
    fab!(:category)
    fab!(:channel) { Fabricate(:category_channel, chatable: category) }

    before do
      SiteSetting.chat_enabled = true
      SiteSetting.enable_public_channels = true
      SiteSetting.chat_allowed_groups = "1|2|#{Group::AUTO_GROUPS[:trust_level_1]}"
      PresenceChannel.clear_all!
    end

    after { PresenceChannel.clear_all! }

    it "uses the chat audience for a public category channel" do
      config = PresenceChannel.new("/chat-reply/#{channel.id}").config

      expect(config.public).to eq(false)
      expect(config.allowed_group_ids).to contain_exactly(*Chat.message_bus_allowed_group_ids)
      expect(config.allowed_user_ids).to be_nil
    end

    it "maps everyone to a logged-in audience" do
      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]

      config = PresenceChannel.new("/chat-reply/#{channel.id}").config

      expect(config.public).to eq(false)
      expect(config.allowed_group_ids).to include(Group::AUTO_GROUPS[:trust_level_0])
      expect(config.allowed_group_ids).not_to include(Group::AUTO_GROUPS[:anonymous_users])
    end

    it "intersects the category permissions with the chat audience for a read-restricted category channel" do
      restricted_channel = Fabricate(:private_category_channel)
      config = PresenceChannel.new("/chat-reply/#{restricted_channel.id}").config

      expect(config.public).to eq(false)
      expect(config.allowed_group_ids).to contain_exactly(*restricted_channel.allowed_group_ids)
      expect(config.required_group_ids).to contain_exactly(*Chat.message_bus_allowed_group_ids)
      expect(config.publish_group_ids).to contain_exactly(
        *restricted_channel.allowed_group_ids.map do |group_id|
          "chat-restricted-category-group-#{group_id}"
        end,
      )
    end

    it "keeps direct message channels limited to their participants" do
      direct_message_channel = Fabricate(:direct_message_channel)
      config = PresenceChannel.new("/chat-reply/#{direct_message_channel.id}").config

      expect(config.public).to eq(false)
      expect(config.allowed_group_ids).to be_nil
      expect(config.allowed_user_ids).to contain_exactly(*direct_message_channel.chatable.user_ids)
    end
  end
end
