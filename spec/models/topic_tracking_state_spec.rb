# frozen_string_literal: true

RSpec.describe TopicTrackingState do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:whisperers_group, :group)
  fab!(:private_message_post)
  let(:private_message_topic) { private_message_post.topic }
  let(:post) { create_post }
  let(:topic) { post.topic }

  shared_examples "does not publish message for private topics" do |method, **arguments|
    it "does not publish a message for a private topic" do
      messages =
        MessageBus.track_publish do
          described_class.public_send(method, private_message_topic, **arguments)
        end

      expect(messages).to eq([])
    end
  end

  shared_examples "publishes message to right groups and users" do |message_bus_channel, method|
    fab!(:public_category) { Fabricate(:category, read_restricted: false) }
    fab!(:topic_in_public_category) { Fabricate(:topic, category: public_category) }
    fab!(:group)
    fab!(:read_restricted_category_with_groups) { Fabricate(:private_category, group: group) }

    fab!(:topic_in_read_restricted_category_with_groups) do
      Fabricate(:topic, category: read_restricted_category_with_groups)
    end

    fab!(:read_restricted_category_with_no_groups) { Fabricate(:category, read_restricted: true) }

    fab!(:topic_in_read_restricted_category_with_no_groups) do
      Fabricate(:topic, category: read_restricted_category_with_no_groups)
    end

    it "publishes to everyone for a publicly readable category" do
      message =
        MessageBus
          .track_publish(message_bus_channel) do
            described_class.public_send(method, topic_in_public_category)
          end
          .first

      data = message.data

      expect(data["topic_id"]).to eq(topic_in_public_category.id)
      expect(message.group_ids).to eq(nil)
      expect(message.user_ids).to eq(nil)
    end

    it "publishes only to administrators and groups with category access" do
      message =
        MessageBus
          .track_publish(message_bus_channel) do
            described_class.public_send(method, topic_in_read_restricted_category_with_groups)
          end
          .first

      data = message.data

      expect(data["topic_id"]).to eq(topic_in_read_restricted_category_with_groups.id)
      expect(message.group_ids).to contain_exactly(Group::AUTO_GROUPS[:admins], group.id)
      expect(message.user_ids).to eq(nil)
    end

    it "publishes only to administrators when no group has category access" do
      message =
        MessageBus
          .track_publish(message_bus_channel) do
            described_class.public_send(method, topic_in_read_restricted_category_with_no_groups)
          end
          .first

      data = message.data

      expect(data["topic_id"]).to eq(topic_in_read_restricted_category_with_no_groups.id)
      expect(message.group_ids).to contain_exactly(Group::AUTO_GROUPS[:admins])
      expect(message.user_ids).to eq(nil)
    end
  end

  shared_examples "publishes only to recipients who can see the topic" do |channel, message_type|
    subject(:recipient_ids) do
      message =
        MessageBus
          .track_publish(channel) { publish(topic_in_category, whisper:) }
          .detect { it.data["message_type"] == message_type }
      Array(message&.user_ids)
    end

    fab!(:group)
    fab!(:whisper_group, :group)
    fab!(:member) { Fabricate(:user, last_seen_at: 1.minute.ago) }
    fab!(:whisperer) { Fabricate(:user, last_seen_at: 1.minute.ago) }
    fab!(:outsider) { Fabricate(:user, last_seen_at: 1.minute.ago) }
    fab!(:moderator) { Fabricate(:moderator, last_seen_at: 1.minute.ago) }
    fab!(:recipient_admin) { Fabricate(:admin, last_seen_at: 1.minute.ago) }

    let(:candidates) { [member, whisperer, outsider, moderator, recipient_admin] }
    let(:category) { Fabricate(:private_category, group:) }
    let(:topic_in_category) { Fabricate(:topic, category:) }
    let(:whisper) { false }
    let(:visible_ids) do
      candidates
        .select { it.guardian.can_see?(topic_in_category) }
        .select { !whisper || it.guardian.can_see_whispers? }
        .map(&:id)
    end

    before do
      SiteSetting.whispers_allowed_groups = whisper_group.id.to_s
      group.add(member)
      group.add(whisperer)
      whisper_group.add(whisperer)
      candidates.each { add_recipient(it, topic_in_category) }
    end

    it "publishes to the members of the category groups and to administrators" do
      expect(recipient_ids).to contain_exactly(member.id, whisperer.id, recipient_admin.id)
    end

    it "publishes to the users who can see the topic" do
      expect(recipient_ids).to match_array(visible_ids)
    end

    context "when a recipient is in two groups that can see the category" do
      let(:other_group) { Fabricate(:group) }
      let(:category) do
        Fabricate(:category, read_restricted: true).tap do
          it.set_permissions(group => :full, other_group => :full)
          it.save!
        end
      end

      before { other_group.add(member) }

      it "publishes to the recipient one time" do
        expect(recipient_ids).to contain_exactly(member.id, whisperer.id, recipient_admin.id)
      end
    end

    context "when no group can see the category" do
      let(:category) { Fabricate(:category, read_restricted: true) }

      it "publishes to administrators only" do
        expect(recipient_ids).to contain_exactly(recipient_admin.id)
      end

      it "publishes to the users who can see the topic" do
        expect(recipient_ids).to match_array(visible_ids)
      end
    end

    context "when logged in users can see the category" do
      let(:category) { Fabricate(:category, permissions: { logged_in_users: :readonly }) }

      it "publishes to every recipient" do
        expect(recipient_ids).to match_array(candidates.map(&:id))
      end

      it "publishes to the users who can see the topic" do
        expect(recipient_ids).to match_array(visible_ids)
      end
    end

    context "when the post is a whisper" do
      let(:whisper) { true }

      it "publishes to whisperers who can see the category" do
        expect(recipient_ids).to contain_exactly(whisperer.id, recipient_admin.id)
      end

      it "publishes to the users who can see the whisper" do
        expect(recipient_ids).to match_array(visible_ids)
      end

      context "when the category is public" do
        let(:category) { Fabricate(:category) }

        it "publishes to whisperers only" do
          expect(recipient_ids).to contain_exactly(whisperer.id, recipient_admin.id)
        end

        it "publishes to the users who can see the whisper" do
          expect(recipient_ids).to match_array(visible_ids)
        end

        context "when the staff group can whisper" do
          before do
            SiteSetting.whispers_allowed_groups =
              "#{Group::AUTO_GROUPS[:staff]}|#{whisper_group.id}"
          end

          it "publishes to staff and to whisperers" do
            expect(recipient_ids).to contain_exactly(moderator.id, whisperer.id, recipient_admin.id)
          end

          it "publishes to the users who can see the whisper" do
            expect(recipient_ids).to match_array(visible_ids)
          end
        end
      end

      context "when no group can whisper" do
        before { SiteSetting.whispers_allowed_groups = "" }

        it "publishes to nobody" do
          expect(recipient_ids).to be_empty
        end

        it "publishes to the users who can see the whisper" do
          expect(recipient_ids).to match_array(visible_ids)
        end
      end
    end
  end

  shared_examples "only publishes unlisted topics to users who can see them" do |channel, method|
    fab!(:unlisted_group, :group)
    fab!(:unlisted_category_member) { Fabricate(:user, groups: [unlisted_group]) }
    fab!(:unlisted_category_moderator) do
      Fabricate(:moderator, groups: [unlisted_group], refresh_auto_groups: true)
    end
    fab!(:trust_level_4_user) { Fabricate(:trust_level_4, refresh_auto_groups: true) }
    fab!(:unlisted_admin) { Fabricate(:admin, refresh_auto_groups: true) }

    it "publishes an unlisted topic in a public category to staff and trust level 4" do
      unlisted_topic = Fabricate(:topic, category: Fabricate(:category), visible: false)

      message =
        MessageBus
          .track_publish(channel) { described_class.public_send(method, unlisted_topic) }
          .first

      expect(message.group_ids).to contain_exactly(
        Group::AUTO_GROUPS[:staff],
        Group::AUTO_GROUPS[:trust_level_4],
      )
      expect(message.user_ids).to eq(nil)
    end

    it "publishes an unlisted topic in a restricted category only to those of them who can see the category" do
      unlisted_topic =
        Fabricate(
          :topic,
          category: Fabricate(:private_category, group: unlisted_group),
          visible: false,
        )

      message =
        MessageBus
          .track_publish(channel) { described_class.public_send(method, unlisted_topic) }
          .first

      included, excluded =
        [
          unlisted_admin,
          unlisted_category_moderator,
          unlisted_category_member,
          trust_level_4_user,
        ].partition { |user| message.audience.include?(group: user.belonging_to_group_ids) }
      expect(included).to contain_exactly(unlisted_admin, unlisted_category_moderator)
      expect(excluded).to contain_exactly(unlisted_category_member, trust_level_4_user)
    end
  end

  describe ".publish_new" do
    include_examples("publishes message to right groups and users", "/new", :publish_new)
    include_examples("does not publish message for private topics", :publish_new)
    include_examples(
      "only publishes unlisted topics to users who can see them",
      "/new",
      :publish_new,
    )

    it "includes tags as objects with id when tagging is enabled" do
      SiteSetting.tagging_enabled = true
      tag1 = Fabricate(:tag)
      tag2 = Fabricate(:tag)
      topic.tags = [tag1, tag2]
      topic.save!

      message = MessageBus.track_publish("/new") { described_class.publish_new(topic) }.first

      expect(message.data["payload"]["tags"]).to contain_exactly(
        { "id" => tag1.id },
        { "id" => tag2.id },
      )
    end

    it "does not include tags when tagging is disabled" do
      SiteSetting.tagging_enabled = false
      tag = Fabricate(:tag)
      topic.tags = [tag]
      topic.save!

      message = MessageBus.track_publish("/new") { described_class.publish_new(topic) }.first

      expect(message.data["payload"]["tags"]).to be_nil
    end
  end

  describe ".publish_latest" do
    include_examples("publishes message to right groups and users", "/latest", :publish_latest)
    include_examples("does not publish message for private topics", :publish_latest)
    include_examples(
      "only publishes unlisted topics to users who can see them",
      "/latest",
      :publish_latest,
    )

    it "can correctly publish latest" do
      message = MessageBus.track_publish("/latest") { described_class.publish_latest(topic) }.first

      data = message.data

      expect(data["topic_id"]).to eq(topic.id)
      expect(data["message_type"]).to eq(described_class::LATEST_MESSAGE_TYPE)
      expect(data["payload"]["archetype"]).to eq(Archetype.default)
      expect(message.group_ids).to eq(nil)
      expect(message.user_ids).to eq(nil)
    end

    it "includes tags as objects with id when tagging is enabled" do
      SiteSetting.tagging_enabled = true
      tag1 = Fabricate(:tag)
      tag2 = Fabricate(:tag)
      topic.tags = [tag1, tag2]
      topic.save!

      message = MessageBus.track_publish("/latest") { described_class.publish_latest(topic) }.first

      expect(message.data["payload"]["tags"]).to contain_exactly(
        { "id" => tag1.id },
        { "id" => tag2.id },
      )
    end

    it "does not publish whisper posts to /latest" do
      post.update_column(:post_type, Post.types[:whisper])

      messages =
        MessageBus.track_publish("/latest") do
          Jobs::PostUpdateTopicTrackingState.new.execute(post_id: post.id)
        end

      expect(messages).to be_empty
    end
  end

  describe ".publish_read" do
    it "correctly publish read" do
      message =
        MessageBus
          .track_publish(described_class.unread_channel_key(post.user.id)) do
            TopicTrackingState.publish_read(post.topic_id, 1, post.user)
          end
          .first

      data = message.data

      expect(message.user_ids).to contain_exactly(post.user_id)
      expect(message.group_ids).to eq(nil)
      expect(data["topic_id"]).to eq(post.topic_id)
      expect(data["message_type"]).to eq(described_class::READ_MESSAGE_TYPE)
      expect(data["payload"]["last_read_post_number"]).to eq(1)
      expect(data["payload"]["highest_post_number"]).to eq(1)
      expect(data["payload"]["notification_level"]).to eq(nil)
    end

    it "correctly publish read for staff" do
      SiteSetting.whispers_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"
      create_post(
        raw: "this is a test post",
        topic: post.topic,
        post_type: Post.types[:whisper],
        user: Fabricate(:admin),
      )

      post.user.grant_admin!

      message =
        MessageBus
          .track_publish(described_class.unread_channel_key(post.user.id)) do
            TopicTrackingState.publish_read(post.topic_id, 1, post.user)
          end
          .first

      data = message.data

      expect(data["payload"]["highest_post_number"]).to eq(2)
    end
  end

  describe "#publish_unread" do
    shared_examples "notifying logged in category watchers" do |granular_permissions_enabled:|
      it "publishes the unread topic to its category watcher" do
        SiteSetting.granular_anonymous_and_logged_in_groups_permissions =
          granular_permissions_enabled
        topic.update!(category: Fabricate(:category, permissions: { logged_in_users: :readonly }))

        message = MessageBus.track_publish("/unread") { described_class.publish_unread(post) }.first

        expect(message.user_ids).to contain_exactly(other_user.id)
      end
    end

    context "when granular permissions are disabled" do
      include_examples "notifying logged in category watchers", granular_permissions_enabled: false
    end

    context "when granular permissions are enabled" do
      include_examples "notifying logged in category watchers", granular_permissions_enabled: true
    end

    let(:other_user) { Fabricate(:user) }
    let!(:other_user_watching_topic) do
      Fabricate(:topic_user_watching, topic: topic, user: other_user)
    end

    it_behaves_like "publishes only to recipients who can see the topic",
                    "/unread",
                    described_class::UNREAD_MESSAGE_TYPE do
      def add_recipient(user, topic)
        TopicUser.change(user.id, topic.id, notification_level: NotificationLevels.all[:tracking])
      end

      def publish(topic, whisper:)
        Fabricate(:post, topic:)
        described_class.publish_unread(Fabricate(whisper ? :whisper : :post, topic:))
      end
    end

    it "can correctly publish unread" do
      message =
        MessageBus.track_publish("/unread") { TopicTrackingState.publish_unread(post) }.first

      data = message.data

      expect(message.user_ids).to contain_exactly(other_user.id)
      expect(message.group_ids).to eq(nil)
      expect(data["topic_id"]).to eq(topic.id)
      expect(data["message_type"]).to eq(described_class::UNREAD_MESSAGE_TYPE)
      expect(data["payload"]["archetype"]).to eq(Archetype.default)
    end

    it "includes tags as objects with id when tagging is enabled" do
      SiteSetting.tagging_enabled = true
      tag1 = Fabricate(:tag)
      tag2 = Fabricate(:tag)
      topic.tags = [tag1, tag2]
      topic.save!

      message =
        MessageBus.track_publish("/unread") { TopicTrackingState.publish_unread(post) }.first

      expect(message.data["payload"]["tags"]).to contain_exactly(
        { "id" => tag1.id },
        { "id" => tag2.id },
      )
    end

    it "does not publish unread to the user who created the post" do
      message =
        MessageBus.track_publish("/unread") { TopicTrackingState.publish_unread(post) }.first

      data = message.data

      expect(message.user_ids).not_to include(post.user_id)
      expect(data["topic_id"]).to eq(topic.id)
      expect(data["message_type"]).to eq(described_class::UNREAD_MESSAGE_TYPE)
      expect(data["payload"]["archetype"]).to eq(Archetype.default)
    end

    it "is not erroring when user_stat is missing" do
      post.user.user_stat.destroy!
      message =
        MessageBus.track_publish("/unread") { TopicTrackingState.publish_unread(post) }.first

      data = message.data

      expect(message.user_ids).to contain_exactly(other_user.id)
    end

    it "publishes whisper post to staff users and members of whisperers group" do
      whisperers_group = Fabricate(:group)
      Fabricate(:topic_user_watching, topic: topic, user: user)
      SiteSetting.whispers_allowed_groups = "#{whisperers_group.id}"
      post.update_column(:post_type, Post.types[:whisper])

      messages = MessageBus.track_publish("/unread") { TopicTrackingState.publish_unread(post) }

      expect(messages).to eq([])

      user.groups << whisperers_group
      other_user.grant_admin!

      message =
        MessageBus.track_publish("/unread") { TopicTrackingState.publish_unread(post) }.first

      expect(message.user_ids).to contain_exactly(user.id, other_user.id)
      expect(message.group_ids).to eq(nil)
    end

    it "does not publish whisper post to non-staff users" do
      SiteSetting.whispers_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"
      post.update_column(:post_type, Post.types[:whisper])

      messages = MessageBus.track_publish("/unread") { TopicTrackingState.publish_unread(post) }

      expect(messages).to eq([])

      other_user.grant_admin!

      message =
        MessageBus.track_publish("/unread") { TopicTrackingState.publish_unread(post) }.first

      expect(message.user_ids).to contain_exactly(other_user.id)
      expect(message.group_ids).to eq(nil)
    end

    it "correctly publishes unread for a post in a restricted category" do
      group = Fabricate(:group)
      category = Fabricate(:private_category, group: group)

      post.topic.update!(category: category)

      messages = MessageBus.track_publish("/unread") { TopicTrackingState.publish_unread(post) }

      expect(messages).to eq([])

      group.add(other_user)

      message =
        MessageBus.track_publish("/unread") { TopicTrackingState.publish_unread(post) }.first

      expect(message.user_ids).to contain_exactly(other_user.id)
      expect(message.group_ids).to eq(nil)
    end

    describe "for a private message" do
      before do
        TopicUser.change(
          private_message_topic.allowed_users.first.id,
          private_message_topic.id,
          notification_level: TopicUser.notification_levels[:tracking],
        )
      end

      it "does not publish a message" do
        messages =
          MessageBus.track_publish { TopicTrackingState.publish_unread(private_message_post) }

        expect(messages).to eq([])
      end
    end

    it "allows plugins to modify the scope via topic_tracking_state_publish_unread_scope modifier" do
      user_to_exclude = Fabricate(:user)
      Fabricate(:topic_user_watching, topic: topic, user: user_to_exclude)

      messages = MessageBus.track_publish("/unread") { TopicTrackingState.publish_unread(post) }
      expect(messages.first.user_ids).to include(user_to_exclude.id)

      plugin = Plugin::Instance.new
      modifier_block = Proc.new { |scope, _post| scope.where.not(user_id: user_to_exclude.id) }
      DiscoursePluginRegistry.register_modifier(
        plugin,
        :topic_tracking_state_publish_unread_scope,
        &modifier_block
      )

      messages = MessageBus.track_publish("/unread") { TopicTrackingState.publish_unread(post) }
      expect(messages.first.user_ids).not_to include(user_to_exclude.id)
    ensure
      DiscoursePluginRegistry.unregister_modifier(
        plugin,
        :topic_tracking_state_publish_unread_scope,
        &modifier_block
      )
    end
  end

  describe "#publish_muted" do
    let(:user) { Fabricate(:user, last_seen_at: Date.today, refresh_auto_groups: true) }
    let(:post) { create_post(user: user) }

    include_examples("does not publish message for private topics", :publish_muted, whisper: false)

    it_behaves_like "publishes only to recipients who can see the topic",
                    "/latest",
                    described_class::MUTED_MESSAGE_TYPE do
      def add_recipient(user, topic)
        TopicUser.change(user.id, topic.id, notification_level: NotificationLevels.all[:muted])
      end

      def publish(topic, whisper:)
        described_class.publish_muted(topic, whisper:)
      end
    end

    it "can correctly publish muted" do
      TopicUser.find_by(topic: topic, user: post.user).update(notification_level: 0)
      messages =
        MessageBus.track_publish("/latest") do
          TopicTrackingState.publish_muted(topic, whisper: false)
        end

      muted_message = messages.find { |message| message.data["message_type"] == "muted" }

      expect(muted_message.data["topic_id"]).to eq(topic.id)
      expect(muted_message.data["message_type"]).to eq(described_class::MUTED_MESSAGE_TYPE)
    end

    it "does not publish when the notification level is not muted" do
      messages =
        MessageBus.track_publish("/latest") do
          TopicTrackingState.publish_muted(topic, whisper: false)
        end
      muted_messages = messages.select { |message| message.data["message_type"] == "muted" }

      expect(muted_messages).to eq([])
    end

    it "does not publish when the user was absent for seven days" do
      TopicUser.find_by(topic: topic, user: post.user).update(notification_level: 0)
      post.user.update(last_seen_at: 8.days.ago)
      messages =
        MessageBus.track_publish("/latest") do
          TopicTrackingState.publish_muted(topic, whisper: false)
        end
      muted_messages = messages.select { |message| message.data["message_type"] == "muted" }
      expect(muted_messages).to eq([])
    end
  end

  describe "#publish_unmuted" do
    let(:user) { Fabricate(:user, last_seen_at: Date.today, refresh_auto_groups: true) }
    let(:second_user) { Fabricate(:user, last_seen_at: Date.today) }
    let(:third_user) { Fabricate(:user, last_seen_at: Date.today) }
    let(:post) { create_post(user: user) }

    include_examples(
      "does not publish message for private topics",
      :publish_unmuted,
      whisper: false,
    )

    it_behaves_like "publishes only to recipients who can see the topic",
                    "/latest",
                    described_class::UNMUTED_MESSAGE_TYPE do
      def add_recipient(user, topic)
        TopicUser.change(user.id, topic.id, notification_level: NotificationLevels.all[:watching])
      end

      def publish(topic, whisper:)
        described_class.publish_unmuted(topic, whisper:)
      end
    end

    it "can correctly publish unmuted" do
      Fabricate(:topic_tag, topic: topic)
      SiteSetting.mute_all_categories_by_default = true
      TopicUser.find_by(topic: topic, user: post.user).update(notification_level: 1)
      CategoryUser.create!(category: topic.category, user: second_user, notification_level: 1)
      TagUser.create!(tag: topic.tags.first, user: third_user, notification_level: 1)
      TagUser.create!(tag: topic.tags.first, user: Fabricate(:user), notification_level: 0)
      messages =
        MessageBus.track_publish("/latest") do
          TopicTrackingState.publish_unmuted(topic, whisper: false)
        end

      unmuted_message = messages.find { |message| message.data["message_type"] == "unmuted" }
      expect(unmuted_message.user_ids.sort).to eq([user.id, second_user.id, third_user.id].sort)
      expect(unmuted_message.data["topic_id"]).to eq(topic.id)
      expect(unmuted_message.data["message_type"]).to eq(described_class::UNMUTED_MESSAGE_TYPE)
    end

    it "does not publish when the notification level is not muted" do
      SiteSetting.mute_all_categories_by_default = true
      TopicUser.find_by(topic: topic, user: post.user).update(notification_level: 0)
      messages =
        MessageBus.track_publish("/latest") do
          TopicTrackingState.publish_unmuted(topic, whisper: false)
        end
      unmuted_messages = messages.select { |message| message.data["message_type"] == "unmuted" }

      expect(unmuted_messages).to eq([])
    end

    it "does not publish when the user was absent for seven days" do
      TopicUser.find_by(topic: topic, user: post.user).update(notification_level: 1)
      post.user.update(last_seen_at: 8.days.ago)
      messages =
        MessageBus.track_publish("/latest") do
          TopicTrackingState.publish_unmuted(topic, whisper: false)
        end
      unmuted_messages = messages.select { |message| message.data["message_type"] == "unmuted" }
      expect(unmuted_messages).to eq([])
    end
  end

  describe "#publish_read_private_message" do
    fab!(:group)
    let(:read_topic_key) { "/private-messages/unread-indicator/#{group_message.id}" }
    let(:read_post_key) { "/topic/#{group_message.id}" }
    let(:group_message) do
      Fabricate(
        :private_message_topic,
        allowed_groups: [group],
        topic_allowed_users: [Fabricate.build(:topic_allowed_user, user: user)],
      )
    end
    let!(:post) { Fabricate(:post, topic: group_message) }

    let!(:post_2) { Fabricate(:post, topic: group_message) }

    before do
      group.add(user)
      group_message.update!(highest_post_number: post_2.post_number)
    end

    it "does not trigger a read count update if no allowed groups have the option enabled" do
      messages =
        MessageBus.track_publish(read_post_key) do
          TopicTrackingState.publish_read_indicator_on_read(
            group_message.id,
            post_2.post_number,
            user.id,
          )
        end

      expect(messages).to be_empty
    end

    context "when the read indicator is enabled" do
      before { group.update!(publish_read_state: true) }

      it "publishes a message to hide the unread indicator" do
        message =
          MessageBus
            .track_publish(read_topic_key) do
              TopicTrackingState.publish_read_indicator_on_read(
                group_message.id,
                post_2.post_number,
                user.id,
              )
            end
            .first

        expect(message.data["topic_id"]).to eq group_message.id
        expect(message.data["show_indicator"]).to eq false
      end

      it "publishes a message to show the unread indicator when a non-member creates a new post" do
        allowed_user = Fabricate(:topic_allowed_user, topic: group_message)
        message =
          MessageBus
            .track_publish(read_topic_key) do
              TopicTrackingState.publish_read_indicator_on_write(
                group_message.id,
                post_2.post_number,
                allowed_user.user_id,
              )
            end
            .first

        expect(message.data["topic_id"]).to eq group_message.id
        expect(message.data["show_indicator"]).to eq true
      end

      it "does not publish the unread indicator if the message is not the last one" do
        messages =
          MessageBus.track_publish(read_topic_key) do
            TopicTrackingState.publish_read_indicator_on_read(
              group_message.id,
              post.post_number,
              user.id,
            )
          end

        expect(messages).to be_empty
      end

      it "does not publish the read indicator if the user is not a group member" do
        allowed_user = Fabricate(:topic_allowed_user, topic: group_message)
        messages =
          MessageBus.track_publish(read_topic_key) do
            TopicTrackingState.publish_read_indicator_on_read(
              group_message.id,
              post_2.post_number,
              allowed_user.user_id,
            )
          end

        expect(messages).to be_empty
      end

      it "publishes a read count update to every client" do
        message =
          MessageBus
            .track_publish(read_post_key) do
              TopicTrackingState.publish_read_indicator_on_read(
                group_message.id,
                post_2.post_number,
                user.id,
              )
            end
            .first

        expect(message.data[:type]).to eq(:read)
        expect(message.data[:readers_count]).to eq(post_2.readers_count)
      end
    end
  end

  it "correctly handles muted categories" do
    post

    report = TopicTrackingState.report(user)
    expect(report.length).to eq(1)

    CategoryUser.create!(
      user_id: user.id,
      notification_level: CategoryUser.notification_levels[:muted],
      category_id: post.topic.category_id,
    )

    create_post(topic_id: post.topic_id)

    report = TopicTrackingState.report(user)
    expect(report.length).to eq(0)

    TopicUser.create!(
      user_id: user.id,
      topic_id: post.topic_id,
      last_read_post_number: 1,
      notification_level: 3,
    )

    report = TopicTrackingState.report(user)
    expect(report.length).to eq(1)
  end

  it "correctly handles indirectly muted categories" do
    parent_category = Fabricate(:category)
    sub_category = Fabricate(:category, parent_category_id: parent_category.id)
    create_post(category: sub_category)

    report = TopicTrackingState.report(user)
    expect(report.length).to eq(1)

    CategoryUser.create!(
      user_id: user.id,
      notification_level: CategoryUser.notification_levels[:muted],
      category_id: parent_category.id,
    )

    report = TopicTrackingState.report(user)
    expect(report.length).to eq(0)

    CategoryUser.create!(
      user_id: user.id,
      notification_level: CategoryUser.notification_levels[:regular],
      category_id: sub_category.id,
    )

    report = TopicTrackingState.report(user)
    expect(report.length).to eq(1)
  end

  it "works when categories are default muted" do
    SiteSetting.mute_all_categories_by_default = true

    post

    report = TopicTrackingState.report(user)
    expect(report.length).to eq(0)

    CategoryUser.create!(
      user_id: user.id,
      notification_level: CategoryUser.notification_levels[:regular],
      category_id: post.topic.category_id,
    )

    create_post(topic_id: post.topic_id)

    report = TopicTrackingState.report(user)
    expect(report.length).to eq(1)
  end

  describe "muted tags" do
    it "remove_muted_tags_from_latest is set to always" do
      SiteSetting.remove_muted_tags_from_latest = "always"
      tag1 = Fabricate(:tag)
      tag2 = Fabricate(:tag)
      Fabricate(:topic_tag, tag: tag1, topic: topic)
      Fabricate(:topic_tag, tag: tag2, topic: topic)
      post

      report = TopicTrackingState.report(user)
      expect(report.length).to eq(1)

      TagUser.create!(
        user_id: user.id,
        notification_level: TagUser.notification_levels[:muted],
        tag_id: tag1.id,
      )

      report = TopicTrackingState.report(user)
      expect(report.length).to eq(0)

      TopicTag.where(topic_id: topic.id).delete_all

      report = TopicTrackingState.report(user)
      expect(report.length).to eq(1)
    end

    it "remove_muted_tags_from_latest is set to only_muted" do
      SiteSetting.remove_muted_tags_from_latest = "only_muted"
      tag1 = Fabricate(:tag)
      tag2 = Fabricate(:tag)
      Fabricate(:topic_tag, tag: tag1, topic: topic)
      Fabricate(:topic_tag, tag: tag2, topic: topic)
      post

      report = TopicTrackingState.report(user)
      expect(report.length).to eq(1)

      TagUser.create!(
        user_id: user.id,
        notification_level: TagUser.notification_levels[:muted],
        tag_id: tag1.id,
      )

      report = TopicTrackingState.report(user)
      expect(report.length).to eq(1)

      TagUser.create!(
        user_id: user.id,
        notification_level: TagUser.notification_levels[:muted],
        tag_id: tag2.id,
      )

      report = TopicTrackingState.report(user)
      expect(report.length).to eq(0)

      TopicTag.where(topic_id: topic.id).delete_all

      report = TopicTrackingState.report(user)
      expect(report.length).to eq(1)
    end

    it "remove_muted_tags_from_latest is set to never" do
      SiteSetting.remove_muted_tags_from_latest = "never"
      tag1 = Fabricate(:tag)
      Fabricate(:topic_tag, tag: tag1, topic: topic)
      post

      report = TopicTrackingState.report(user)
      expect(report.length).to eq(1)

      TagUser.create!(
        user_id: user.id,
        notification_level: TagUser.notification_levels[:muted],
        tag_id: tag1.id,
      )

      report = TopicTrackingState.report(user)
      expect(report.length).to eq(1)
    end
  end

  it "correctly handles dismissed topics" do
    freeze_time 1.minute.ago
    user.update!(created_at: Time.now)
    post

    report = TopicTrackingState.report(user)
    expect(report.length).to eq(1)

    DismissedTopicUser.create!(user_id: user.id, topic_id: post.topic_id, created_at: Time.zone.now)
    CategoryUser.create!(
      user_id: user.id,
      notification_level: CategoryUser.notification_levels[:regular],
      category_id: post.topic.category_id,
      last_seen_at: post.topic.created_at,
    )

    report = TopicTrackingState.report(user)
    expect(report.length).to eq(0)
  end

  it "correctly handles capping" do
    post1 = create_post
    Fabricate(:post, topic: post1.topic)

    post2 = create_post
    Fabricate(:post, topic: post2.topic)

    post3 = create_post
    Fabricate(:post, topic: post3.topic)

    tracking = {
      notification_level: TopicUser.notification_levels[:tracking],
      last_read_post_number: 1,
    }

    TopicUser.change(user.id, post1.topic_id, tracking)
    TopicUser.change(user.id, post2.topic_id, tracking)
    TopicUser.change(user.id, post3.topic_id, tracking)

    report = TopicTrackingState.report(user)
    expect(report.length).to eq(3)
  end

  describe "tag support" do
    before do
      SiteSetting.tagging_enabled = true
      SiteSetting.create_tag_allowed_groups = "10"

      post.topic.notifier.watch_topic!(post.topic.user_id)

      DiscourseTagging.tag_topic_by_names(post.topic, Guardian.new(user), %w[bananas apples])
    end

    it "includes tags based on the `tagging_enabled` site setting" do
      SiteSetting.tagging_enabled = false

      report = TopicTrackingState.report(user)
      expect(report.length).to eq(1)
      row = report[0]
      expect(row.respond_to? :tags).to eq(false)

      SiteSetting.tagging_enabled = true

      report = TopicTrackingState.report(user)
      expect(report.length).to eq(1)
      row = report[0]
      expect(row.tags.map { |t| t["id"] }).to contain_exactly(
        *Tag.where(name: %w[apples bananas]).pluck(:id),
      )
    end
  end

  it "correctly gets the tracking state" do
    report = TopicTrackingState.report(user)
    expect(report.length).to eq(0)

    post.topic.notifier.watch_topic!(post.topic.user_id)

    report = TopicTrackingState.report(user)

    expect(report.length).to eq(1)
    row = report[0]

    expect(row.topic_id).to eq(post.topic_id)
    expect(row.highest_post_number).to eq(1)
    expect(row.last_read_post_number).to eq(nil)
    expect(row.user_id).to eq(user.id)

    # lets not leak out random users
    expect(TopicTrackingState.report(post.user)).to be_empty

    # lets not return anything if we scope on non-existing topic
    expect(TopicTrackingState.report(user, post.topic_id + 1)).to be_empty

    # when we reply the poster should have an unread row
    create_post(user: user, topic: post.topic)

    report = TopicTrackingState.report(user)
    expect(report.length).to eq(0)

    report = TopicTrackingState.report(post.user)
    expect(report.length).to eq(1)

    row = report[0]

    expect(row.topic_id).to eq(post.topic_id)
    expect(row.highest_post_number).to eq(2)
    expect(row.last_read_post_number).to eq(1)
    expect(row.user_id).to eq(post.user_id)

    # when we have no permission to see a category, don't show its stats
    category = Fabricate(:category, read_restricted: true)

    post.topic.category_id = category.id
    post.topic.save

    expect(TopicTrackingState.report(post.user)).to be_empty
    expect(TopicTrackingState.report(user)).to be_empty
  end

  it "does not report a topic as unread when its only new post is a small action" do
    TopicUser.change(
      user.id,
      topic.id,
      notification_level: TopicUser.notification_levels[:tracking],
      last_read_post_number: 1,
    )

    topic.add_small_action(Discourse.system_user, "closed.enabled")

    expect(topic.reload.highest_post_number).to eq(1)
    expect(TopicTrackingState.report(user).map(&:topic_id)).not_to include(topic.id)
  end

  describe ".report" do
    shared_examples "reporting logged in category topics" do |granular_permissions_enabled:|
      it "includes permitted topics and excludes private category topics" do
        SiteSetting.granular_anonymous_and_logged_in_groups_permissions =
          granular_permissions_enabled
        author = Fabricate(:admin)
        category = Fabricate(:category, permissions: { logged_in_users: :readonly })
        public_post = create_post(category: category, user: author)
        private_category = Fabricate(:private_category, group: Fabricate(:group))
        create_post(category: private_category, user: author)

        report = TopicTrackingState.report(user)

        expect(report.map(&:topic_id)).to eq([public_post.topic_id])
      end
    end

    context "when granular permissions are disabled" do
      include_examples "reporting logged in category topics", granular_permissions_enabled: false
    end

    context "when granular permissions are enabled" do
      include_examples "reporting logged in category topics", granular_permissions_enabled: true
    end

    it "returns empty tracking data until missing user options are restored" do
      user.user_option.destroy!
      user.reload

      expect(TopicTrackingState.report(user)).to be_empty
      expect(TopicTrackingState.report_count_by_type(user, type: "unread")).to eq(0)
    end

    it "uses account creation until a separate last-seen update advances the visit boundary" do
      user.update_columns(created_at: 1.week.ago, previous_visit_at: nil)
      user.user_option.update!(new_topic_duration_minutes: User::NewTopicDuration::LAST_VISIT)
      user.user_stat.update!(new_since: 1.hour.ago)
      old_topic = Fabricate(:topic, created_at: 2.days.ago)

      expect(TopicTrackingState.report(user).map(&:topic_id)).to eq([old_topic.id])

      user.update_columns(previous_visit_at: 5.days.ago, last_seen_at: 1.day.ago)
      User.find(user.id).update_last_seen!(force: true)

      expect(TopicTrackingState.report(user)).to be_empty
      expect(TopicTrackingState.report_count_by_type(user, type: "new")).to eq(0)
    end

    it "rechecks whisper access for historical candidates" do
      SiteSetting.whispers_allowed_groups = whisperers_group.id.to_s
      old_topic =
        Fabricate(
          :topic,
          highest_post_number: 1,
          highest_staff_post_number: 2,
          updated_at: 2.years.ago,
        )
      Fabricate(:topic_user_tracking, user:, topic: old_topic, last_read_post_number: 1)
      UserStat.refresh_unread_checkpoint(user.id)

      expect(TopicTrackingState.report(user)).to be_empty
      whisperers_group.add(user)
      expect(TopicTrackingState.report(User.find(user.id)).map(&:topic_id)).to eq([old_topic.id])
    end

    it "correctly reports topics with staff posts" do
      SiteSetting.whispers_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"
      create_post(raw: "this is a test post", topic: topic, user: post.user)

      create_post(
        raw: "this is a test post",
        topic: topic,
        post_type: Post.types[:whisper],
        user: user,
      )

      post.user.grant_admin!

      state = TopicTrackingState.report(post.user)

      expect(state.map(&:topic_id)).to contain_exactly(topic.id)
    end
  end

  describe ".report_totals" do
    fab!(:user2, :user)

    it "correctly returns combined new + unread totals" do
      report = TopicTrackingState.report_totals(user)
      expect(report).to eq({ new: 0 })

      post.topic.notifier.watch_topic!(post.topic.user_id)

      report = TopicTrackingState.report_totals(user)
      expect(report).to eq({ new: 1 })

      create_post(user: user, topic: post.topic)

      # when user replies, they have 0 combined new+unread count
      report = TopicTrackingState.report_totals(user)
      expect(report).to eq({ new: 0 })

      # when we reply the poster will have one combined new+unread item
      report = TopicTrackingState.report_totals(post.user)
      expect(report).to eq({ new: 1 })

      create_post(user: user2, topic: post.topic)

      # when a third user replies, the original user should have one combined new+unread item
      report = TopicTrackingState.report_totals(user)
      expect(report).to eq({ new: 1 })

      # the post user still has one combined new+unread item
      report = TopicTrackingState.report_totals(post.user)
      expect(report).to eq({ new: 1 })

      post2 = create_post
      post2.topic.notifier.watch_topic!(user.id)

      # watching another new topic bumps the combined new+unread count
      report = TopicTrackingState.report_totals(user)
      expect(report).to eq({ new: 2 })
    end

    it "respects treat_as_new_topic_start_date user option" do
      report = TopicTrackingState.report_totals(user)
      expect(report).to eq({ new: 0 })

      post.topic.notifier.watch_topic!(post.topic.user_id)

      report = TopicTrackingState.report_totals(user)
      expect(report).to eq({ new: 1 })

      user.user_option.new_topic_duration_minutes = 5
      user.user_option.save
      post.topic.created_at = 10.minutes.ago
      post.topic.save

      report = TopicTrackingState.report_totals(user)
      expect(report).to eq({ new: 0 })
    end
  end

  describe ".publish_recover" do
    include_examples("publishes message to right groups and users", "/recover", :publish_recover)
    include_examples("does not publish message for private topics", :publish_recover)
    include_examples(
      "only publishes unlisted topics to users who can see them",
      "/recover",
      :publish_recover,
    )
  end

  describe ".publish_delete" do
    include_examples("publishes message to right groups and users", "/delete", :publish_delete)
    include_examples("does not publish message for private topics", :publish_delete)
  end

  describe ".publish_destroy" do
    include_examples("publishes message to right groups and users", "/destroy", :publish_destroy)
    include_examples("does not publish message for private topics", :publish_destroy)
  end

  describe "#publish_dismiss_new_posts" do
    it "publishes the right message to the right users" do
      messages =
        MessageBus.track_publish(TopicTrackingState.unread_channel_key(user.id)) do
          TopicTrackingState.publish_dismiss_new_posts(user.id, topic_ids: [topic.id])
        end

      expect(messages.size).to eq(1)

      message = messages.first

      expect(message.data["payload"]["topic_ids"]).to contain_exactly(topic.id)
      expect(message.user_ids).to eq([user.id])
    end
  end

  context "with restricted tags under only_muted" do
    before do
      SiteSetting.tagging_enabled = true
      SiteSetting.remove_muted_tags_from_latest = "only_muted"
    end

    it "ignores hidden tags when filtering muted topics from tracking state" do
      muted_tag = Fabricate(:tag, name: "tts-muted-tag")
      other_visible_tag = Fabricate(:tag, name: "tts-other-tag")
      hidden_tag = Fabricate(:tag, name: "tts-hidden-tag")
      Fabricate(
        :tag_group,
        permissions: {
          "staff" => TagGroupPermission.permission_types[:full],
        },
        tags: [hidden_tag],
      )
      TagUser.change(user.id, muted_tag.id, NotificationLevels.all[:muted])
      TagUser.change(user.id, hidden_tag.id, NotificationLevels.all[:muted])

      hidden_only_topic = Fabricate(:post, topic: Fabricate(:topic, tags: [hidden_tag])).topic
      Fabricate(:post, topic: Fabricate(:topic, tags: [muted_tag, hidden_tag]))
      muted_and_visible_topic =
        Fabricate(:post, topic: Fabricate(:topic, tags: [muted_tag, other_visible_tag])).topic

      report_ids = TopicTrackingState.report(user).map(&:topic_id)

      expect(report_ids).to contain_exactly(hidden_only_topic.id, muted_and_visible_topic.id)
    end
  end
end
