# frozen_string_literal: true

RSpec.describe DiscourseEvents::Livestream::TopicChatChannel do
  fab!(:category)
  fab!(:board, :group)
  fab!(:invitee) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:outsider) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:moderator)
  fab!(:admin)

  before do
    SiteSetting.discourse_events_enabled = true
    SiteSetting.discourse_post_event_enabled = true
    SiteSetting.chat_enabled = true
    Jobs.run_later!
    board.add(invitee)
  end

  def create_channel(status: :private, raw_invitees: [board.name], in_category: nil)
    topic = Fabricate(:topic, category: in_category || category)
    post = Fabricate(:post, topic:)
    DiscourseEvents::Events::Event.create!(
      id: post.id,
      original_starts_at: 1.hour.from_now,
      original_ends_at: 2.hours.from_now,
      location: "https://www.youtube.com/live/abc123",
      status: DiscourseEvents::Events::Event.statuses[status],
      raw_invitees:,
      livestream: true,
    )
    topic.reload.topic_chat_channel
  end

  describe ".inaccessible_to" do
    it "includes the channel for anonymous visitors" do
      channel = create_channel

      expect(described_class.inaccessible_to(nil).pluck(:chat_channel_id)).to eq(
        [channel.chat_channel_id],
      )
    end

    it "includes the channel for members outside the invited groups" do
      channel = create_channel

      expect(described_class.inaccessible_to(outsider).pluck(:chat_channel_id)).to eq(
        [channel.chat_channel_id],
      )
    end

    it "excludes the channel for members of an invited group" do
      create_channel

      expect(described_class.inaccessible_to(invitee).pluck(:chat_channel_id)).to be_empty
    end

    it "excludes the channel for staff" do
      create_channel

      expect(described_class.inaccessible_to(moderator).pluck(:chat_channel_id)).to be_empty
      expect(described_class.inaccessible_to(admin).pluck(:chat_channel_id)).to be_empty
      expect(
        described_class.inaccessible_to(Discourse.system_user).pluck(:chat_channel_id),
      ).to be_empty
    end

    it "excludes channels of events that are not private" do
      create_channel(status: :public, raw_invitees: nil)

      expect(described_class.inaccessible_to(nil).pluck(:chat_channel_id)).to be_empty
      expect(described_class.inaccessible_to(outsider).pluck(:chat_channel_id)).to be_empty
    end

    it "includes the channel of a private event with no invited groups" do
      channel = create_channel(raw_invitees: nil)

      expect(described_class.inaccessible_to(outsider).pluck(:chat_channel_id)).to eq(
        [channel.chat_channel_id],
      )
      expect(described_class.inaccessible_to(invitee).pluck(:chat_channel_id)).to eq(
        [channel.chat_channel_id],
      )
    end

    it "keeps including the channel once the event's post is trashed" do
      channel = create_channel
      channel.topic.first_post.trash!(admin)

      expect(described_class.inaccessible_to(outsider).pluck(:chat_channel_id)).to eq(
        [channel.chat_channel_id],
      )
      expect(described_class.inaccessible_to(invitee).pluck(:chat_channel_id)).to be_empty
      expect(channel.chat_channel.read_restricted?).to eq(true)
    end

    it "includes the channel for everyone but staff once the event is removed" do
      channel = create_channel(status: :public, raw_invitees: nil)
      channel.topic.first_post.event.destroy!

      expect(described_class.inaccessible_to(nil).pluck(:chat_channel_id)).to eq(
        [channel.chat_channel_id],
      )
      expect(described_class.inaccessible_to(invitee).pluck(:chat_channel_id)).to eq(
        [channel.chat_channel_id],
      )
      expect(described_class.inaccessible_to(moderator).pluck(:chat_channel_id)).to be_empty
      expect(Chat::Publisher.permissions(channel.chat_channel.reload)).to eq(
        group_ids:
          Chat::CategoryChannel::STAFF_GROUP_IDS.map do |group_id|
            Chat.restricted_category_message_bus_audience_id(group_id)
          end,
      )
    end

    it "keeps including the channel once the event is no longer a livestream" do
      channel = create_channel
      channel.topic.first_post.event.update!(livestream: false)

      expect(described_class.inaccessible_to(outsider).pluck(:chat_channel_id)).to eq(
        [channel.chat_channel_id],
      )
    end
  end

  describe "channel audience" do
    it "reports a private event's channel as restricted to staff and the invited groups" do
      channel = create_channel.chat_channel

      expect(channel.read_restricted?).to eq(true)
      expect(channel.allowed_group_ids).to contain_exactly(
        Group::AUTO_GROUPS[:admins],
        Group::AUTO_GROUPS[:moderators],
        Group::AUTO_GROUPS[:staff],
        board.id,
      )
    end

    it "addresses only those groups when publishing" do
      channel = create_channel.chat_channel

      expect(Chat::Publisher.permissions(channel)).to eq(
        group_ids:
          [
            Group::AUTO_GROUPS[:admins],
            Group::AUTO_GROUPS[:moderators],
            Group::AUTO_GROUPS[:staff],
            board.id,
          ].map { |group_id| Chat.restricted_category_message_bus_audience_id(group_id) },
      )
    end

    it "leaves the channel of a public event addressed as its category" do
      channel = create_channel(status: :public, raw_invitees: nil).chat_channel

      expect(channel.read_restricted?).to eq(false)
      expect(Chat::Publisher.permissions(channel)).not_to have_key(:group_ids)
    end
  end

  describe "channel audience in a restricted category" do
    fab!(:members, :group)
    fab!(:invitee_without_access) { Fabricate(:user, refresh_auto_groups: true) }
    fab!(:invitee_with_access) { Fabricate(:user, refresh_auto_groups: true) }

    before do
      category.set_permissions(members => :full)
      category.save!
      board.add(invitee_without_access)
      board.add(invitee_with_access)
      members.add(invitee_with_access)
    end

    def message_bus_group_ids(user)
      Chat.message_bus_group_ids_for(
        user.belonging_to_group_ids + [Group::AUTO_GROUPS[:logged_in_users]],
        user: user,
      )
    end

    def delivers?(permissions, user)
      Array(permissions[:user_ids]).include?(user.id) ||
        Array(permissions[:group_ids]).intersect?(message_bus_group_ids(user))
    end

    it "addresses invitees and staff only when they can also access the category" do
      permissions = Chat::Publisher.permissions(create_channel.chat_channel)

      expect(delivers?(permissions, invitee_with_access)).to eq(true)
      expect(delivers?(permissions, invitee_without_access)).to eq(false)
      expect(delivers?(permissions, outsider)).to eq(false)
      expect(delivers?(permissions, moderator)).to eq(false)
    end

    it "keeps invited groups that cannot access the category out of the group audience" do
      channel = create_channel.chat_channel

      expect(channel.allowed_group_ids).to contain_exactly(Group::AUTO_GROUPS[:admins])
      expect(channel.allowed_user_ids).to contain_exactly(invitee_with_access.id)
    end

    it "keeps the staff moderation exception subject to category access" do
      SiteSetting.suppress_secured_categories_from_admin = true
      channel = create_channel.chat_channel
      expect(moderator.guardian.can_join_chat_channel?(channel)).to eq(false)
      expect(admin.guardian.can_join_chat_channel?(channel)).to eq(false)
      expect(delivers?(Chat::Publisher.permissions(channel), moderator)).to eq(false)
      expect(delivers?(Chat::Publisher.permissions(channel), admin)).to eq(false)

      members.add(moderator)
      members.add(admin)
      moderator.reload
      admin.reload
      channel.reload
      expect(moderator.guardian.can_join_chat_channel?(channel)).to eq(true)
      expect(admin.guardian.can_join_chat_channel?(channel)).to eq(true)
      expect(delivers?(Chat::Publisher.permissions(channel), moderator)).to eq(true)
      expect(delivers?(Chat::Publisher.permissions(channel), admin)).to eq(true)
    end

    it "includes category-qualified staff in presence and the member list" do
      SiteSetting.suppress_secured_categories_from_admin = true
      members.add(moderator)
      channel = create_channel.chat_channel
      channel.add(moderator)
      channel.add(admin)

      presence = PresenceChannel.new("/chat-reply/#{channel.id}")
      expect(presence.config.allowed_user_ids).to include(moderator.id)
      expect(presence.config.allowed_user_ids).not_to include(admin.id)
      expect(Chat::ChannelMembershipsQuery.call(channel:).pluck(:user_id)).to eq([moderator.id])
      expect(Chat::Publisher.permissions(channel).fetch(:user_ids, [])).not_to include(moderator.id)
    end

    it "keeps staff invitations dependent on current staff membership" do
      members.add(moderator)
      channel =
        create_channel(raw_invitees: [Group.find(Group::AUTO_GROUPS[:staff]).name]).chat_channel
      permissions = Chat::Publisher.permissions(channel)

      expect(channel.allowed_user_ids).to include(moderator.id)
      expect(permissions.fetch(:user_ids, [])).not_to include(moderator.id)
      expect(delivers?(permissions, moderator)).to eq(true)

      moderator.revoke_moderation!
      former_moderator = User.find(moderator.id)
      expect(former_moderator.guardian.can_join_chat_channel?(channel)).to eq(false)
      expect(delivers?(permissions, former_moderator)).to eq(false)
    end

    it "rechecks the staff exception for retained messages after demotion" do
      members.add(moderator)
      channel = create_channel.chat_channel
      permissions = Chat::Publisher.permissions(channel)

      expect(moderator.guardian.can_join_chat_channel?(channel)).to eq(true)
      expect(permissions.fetch(:user_ids, [])).not_to include(moderator.id)

      client_for =
        lambda do |user|
          MessageBus::Client.new(
            client_id: "livestream-staff-audience",
            user_id: user.id,
            group_ids: message_bus_group_ids(user),
            message_bus: MessageBus,
          )
        end
      retained_messages =
        ["/chat/#{channel.id}", "/presence/chat-reply/#{channel.id}"].map do |name|
          MessageBus::Message
            .new(1, 1, name, "{}")
            .tap do |message|
              message.group_ids = permissions[:group_ids]
              message.user_ids = permissions[:user_ids]
            end
        end
      retained_messages.each do |message|
        expect(client_for.call(moderator).allowed?(message)).to eq(true)
      end

      moderator.revoke_moderation!
      former_moderator = User.find(moderator.id)

      expect(former_moderator.guardian.can_join_chat_channel?(channel)).to eq(false)
      retained_messages.each do |message|
        expect(client_for.call(former_moderator).allowed?(message)).to eq(false)
      end
    end

    it "limits the readonly staff exception to current suppressed administrators" do
      SiteSetting.suppress_secured_categories_from_admin = true
      category.set_permissions(members => :readonly)
      category.save!
      members.add(admin)
      members.add(moderator)
      channel = create_channel.chat_channel
      permissions = Chat::Publisher.permissions(channel)

      expect(admin.guardian.can_join_chat_channel?(channel)).to eq(true)
      expect(delivers?(permissions, admin)).to eq(true)
      expect(moderator.guardian.can_join_chat_channel?(channel)).to eq(false)
      expect(delivers?(permissions, moderator)).to eq(false)

      admin.revoke_admin!
      former_admin = User.find(admin.id)

      expect(former_admin.guardian.can_join_chat_channel?(channel)).to eq(false)
      expect(delivers?(permissions, former_admin)).to eq(false)
    end

    it "preserves the explicit invitee audience even without a group audience" do
      channel = create_channel.chat_channel
      channel.stubs(:message_bus_group_ids).returns([])

      expect(Chat::Publisher.permissions(channel)).to eq(user_ids: [invitee_with_access.id])
    end

    it "stops addressing an invitee whose category access is revoked" do
      channel = create_channel.chat_channel
      expect(delivers?(Chat::Publisher.permissions(channel), invitee_with_access)).to eq(true)

      members.remove(invitee_with_access)

      expect(
        delivers?(
          Chat::Publisher.permissions(
            DiscourseEvents::Livestream::TopicChatChannel.last.chat_channel,
          ),
          invitee_with_access,
        ),
      ).to eq(false)
    end

    it "drops invitees without category access when the topic moves into a restricted category" do
      public_category = Fabricate(:category)
      topic_chat_channel = create_channel(in_category: public_category)
      expect(
        delivers?(
          Chat::Publisher.permissions(topic_chat_channel.chat_channel),
          invitee_without_access,
        ),
      ).to eq(true)

      topic_chat_channel.topic.update!(category:)

      expect(
        delivers?(
          Chat::Publisher.permissions(
            DiscourseEvents::Livestream::TopicChatChannel.last.chat_channel,
          ),
          invitee_without_access,
        ),
      ).to eq(false)
    end
  end
end
