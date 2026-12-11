# frozen_string_literal: true

describe Chat do
  before do
    SiteSetting.clean_up_uploads = true
    SiteSetting.clean_orphan_uploads_grace_period_hours = 1
    Jobs::CleanUpUploads.new.reset_last_cleanup!
    SiteSetting.chat_enabled = true
  end

  describe "MessageBus group lookup" do
    it "does not match retained audiences from before category permission enforcement" do
      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
      moderator = Fabricate(:moderator)
      channel =
        Fabricate(:private_category_channel, group: Group.find(Group::AUTO_GROUPS[:moderators]))
      client =
        MessageBus::Client.new(
          client_id: "versioned-category-audience",
          user_id: moderator.id,
          group_ids:
            Chat.message_bus_group_ids_for(
              moderator.belonging_to_group_ids + [Group::AUTO_GROUPS[:logged_in_users]],
            ),
          message_bus: MessageBus,
        )
      retained_message = MessageBus::Message.new(1, 1, "/chat/#{channel.id}", "{}")
      retained_message.group_ids = [
        "chat-restricted-category-group-#{Group::AUTO_GROUPS[:moderators]}",
        "chat-restricted-category-readonly-admin-group-#{Group::AUTO_GROUPS[:moderators]}",
        "chat-restricted-category-v2-group-#{Group::AUTO_GROUPS[:moderators]}",
        "chat-restricted-category-v2-readonly-admin-group-#{Group::AUTO_GROUPS[:moderators]}",
        "chat-restricted-category-v3-group-#{Group::AUTO_GROUPS[:moderators]}",
        "chat-restricted-category-v3-readonly-admin-group-#{Group::AUTO_GROUPS[:moderators]}",
      ]

      expect(client.allowed?(retained_message)).to eq(false)

      retained_message.group_ids = channel.message_bus_group_ids
      expect(client.allowed?(retained_message)).to eq(true)
    end

    it "revokes retained implicit administrator audiences when suppression is enabled" do
      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
      SiteSetting.suppress_secured_categories_from_admin = false
      admin = Fabricate(:admin)
      channel = Fabricate(:private_category_channel, group: Fabricate(:group))
      explicit_channel =
        Fabricate(:private_category_channel, group: Group.find(Group::AUTO_GROUPS[:admins]))
      messages =
        [channel, explicit_channel].flat_map do |chat_channel|
          ["/chat/#{chat_channel.id}", "/presence/chat-reply/#{chat_channel.id}"].map do |name|
            MessageBus::Message
              .new(1, 1, name, "{}")
              .tap { |message| message.group_ids = chat_channel.message_bus_group_ids }
          end
        end
      client =
        MessageBus::Client.new(
          client_id: "implicit-admin-audience",
          user_id: admin.id,
          group_ids: Chat.message_bus_group_ids_for(Group.pluck(:id), user: admin),
          message_bus: MessageBus,
        )
      env = Rack::MockRequest.env_for(Discourse.base_url)
      env["__mb"] = { group_ids: Group.pluck(:id), is_admin: true }
      allow(CurrentUser).to receive(:lookup_from_env).with(env).and_return(admin)
      client.group_ids = MessageBus.group_ids_lookup.call(env)
      expect(messages.map { |message| client.allowed?(message) }).to eq([true, true, true, true])

      SiteSetting.suppress_secured_categories_from_admin = true
      client.group_ids = Chat.message_bus_group_ids_for(Group.pluck(:id), user: admin)
      expect(messages.map { |message| client.allowed?(message) }).to eq([false, false, true, true])
    end

    it "preserves explicit readonly administrator audiences across suppression changes" do
      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
      group = Fabricate(:group)
      admin = Fabricate(:admin)
      group.add(admin)
      channel = Fabricate(:private_category_channel, group: group)
      channel.category.category_groups.update_all(
        permission_type: CategoryGroup.permission_types[:readonly],
      )
      readonly_audience =
        Chat.restricted_category_message_bus_audience_id(group.id, readonly_admin: true)

      [false, true].each do |suppressed|
        SiteSetting.suppress_secured_categories_from_admin = suppressed
        messages =
          ["/chat/#{channel.id}", "/presence/chat-reply/#{channel.id}"].map do |name|
            MessageBus::Message
              .new(1, 1, name, "{}")
              .tap { |message| message.group_ids = channel.message_bus_group_ids }
          end
        expect(channel.message_bus_group_ids).to include(readonly_audience)

        SiteSetting.suppress_secured_categories_from_admin = !suppressed
        expect(admin.guardian.can_join_chat_channel?(channel)).to eq(true)
        client =
          MessageBus::Client.new(
            client_id: "readonly-admin-toggle",
            user_id: admin.id,
            group_ids: Chat.message_bus_group_ids_for(Group.pluck(:id), user: admin),
            message_bus: MessageBus,
          )
        expect(messages.map { |message| client.allowed?(message) }).to eq([true, true])
      end
    end

    it "builds suppressed administrator chat audiences from actual memberships without changing core groups" do
      SiteSetting.suppress_secured_categories_from_admin = true
      SiteSetting.granular_anonymous_and_logged_in_groups_permissions = true
      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
      admin = Fabricate(:admin)
      group = Fabricate(:group)
      group.add(admin)
      core_group_ids = Group.pluck(:id) + [Group::AUTO_GROUPS[:logged_in_users]]
      env = Rack::MockRequest.env_for(Discourse.base_url)
      env["__mb"] = { group_ids: core_group_ids, is_admin: true }
      allow(CurrentUser).to receive(:lookup_from_env).with(env).and_return(admin)

      expect(MessageBus.group_ids_lookup.call(env)).to contain_exactly(
        *core_group_ids,
        *(
          admin.belonging_to_group_ids + [Group::AUTO_GROUPS[:logged_in_users]]
        ).flat_map do |group_id|
          [
            Chat.restricted_category_message_bus_audience_id(group_id),
            Chat.restricted_category_message_bus_audience_id(group_id, readonly_admin: true),
            Chat.restricted_category_message_bus_audience_id(group_id, staff: true),
          ]
        end,
      )
    end

    it "preserves mandatory administrator chat access without granting unrelated category audiences" do
      SiteSetting.suppress_secured_categories_from_admin = true
      admin = Fabricate(:admin)
      chat_group = Fabricate(:group)
      SiteSetting.granular_anonymous_and_logged_in_groups_permissions = false
      SiteSetting.chat_allowed_groups = chat_group.id
      core_group_ids = Group.pluck(:id)

      expect(Chat.allowed_group_ids).to include(Group::AUTO_GROUPS[:admins])
      expect(Chat.message_bus_group_ids_for(core_group_ids, user: admin)).to contain_exactly(
        *core_group_ids,
        *(
          admin.belonging_to_group_ids + [Group::AUTO_GROUPS[:logged_in_users]] +
            [Group::AUTO_GROUPS[:everyone]]
        ).flat_map do |group_id|
          [
            Chat.restricted_category_message_bus_audience_id(group_id),
            Chat.restricted_category_message_bus_audience_id(group_id, readonly_admin: true),
            Chat.restricted_category_message_bus_audience_id(group_id, staff: true),
          ]
        end,
      )
    end
  end

  describe "reply presence audiences" do
    it "rejects retained raw-group typing audiences without blocking current or direct audiences" do
      SiteSetting.suppress_secured_categories_from_admin = true
      admin = Fabricate(:admin)
      group = Fabricate(:group)
      client =
        MessageBus::Client.new(
          client_id: "typing-audience",
          user_id: admin.id,
          group_ids: Chat.message_bus_group_ids_for(Group.pluck(:id), user: admin),
          message_bus: MessageBus,
        )

      %w[/presence/chat-reply/1 /presence/chat-reply/1/thread/2].each do |name|
        message = MessageBus::Message.new(1, 1, name, "{}")
        message.group_ids = [group.id]
        expect(client.allowed?(message)).to eq(false)

        message.group_ids = [
          Chat.restricted_category_message_bus_audience_id(Group::AUTO_GROUPS[:admins]),
        ]
        expect(client.allowed?(message)).to eq(true)

        message.group_ids = nil
        message.user_ids = [admin.id]
        expect(client.allowed?(message)).to eq(true)
      end
    end

    it "uses scoped category audiences for channel and thread typing broadcasts" do
      SiteSetting.suppress_secured_categories_from_admin = true
      group = Fabricate(:group)
      user = Fabricate(:user)
      group.add(user)
      channel = Fabricate(:private_category_channel, group: group, threading_enabled: true)
      thread = Fabricate(:chat_thread, channel: channel)

      ["/chat-reply/#{channel.id}", "/chat-reply/#{channel.id}/thread/#{thread.id}"].each do |name|
        presence = PresenceChannel.new(name)
        messages =
          MessageBus.track_publish(presence.message_bus_channel_name) do
            presence.present(user_id: user.id, client_id: SecureRandom.hex)
          end

        expect(messages.size).to eq(1)
        expect(messages.first.group_ids).to contain_exactly(
          Chat.restricted_category_message_bus_audience_id(group.id),
        )
        expect(messages.first.user_ids).to be_nil
      end
    end

    it "keeps direct message typing broadcasts limited to their participants" do
      channel = Fabricate(:direct_message_channel)
      user = channel.direct_message.users.first
      presence = PresenceChannel.new("/chat-reply/#{channel.id}")
      messages =
        MessageBus.track_publish(presence.message_bus_channel_name) do
          presence.present(user_id: user.id, client_id: SecureRandom.hex)
        end

      expect(messages.size).to eq(1)
      expect(messages.first.user_ids).to match_array(channel.allowed_user_ids)
      expect(messages.first.group_ids).to be_nil
    end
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
end
