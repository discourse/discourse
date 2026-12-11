# frozen_string_literal: true

RSpec.describe TopicViewDetailsSerializer do
  describe "#allowed_users" do
    it "lists all individual participants regardless of group membership visibility" do
      participant = Fabricate(:user)
      another_participant = Fabricate(:user)

      participant_group = Fabricate(:group)
      participant_group.add(participant)
      participant_group.add(another_participant)

      pm =
        Fabricate(
          :private_message_topic,
          topic_allowed_users: [
            Fabricate.build(:topic_allowed_user, user: participant),
            Fabricate.build(:topic_allowed_user, user: another_participant),
          ],
          topic_allowed_groups: [Fabricate.build(:topic_allowed_group, group: participant_group)],
        )

      serializer =
        described_class.new(TopicView.new(pm, participant), scope: Guardian.new(participant))
      allowed_users = serializer.as_json.dig(:topic_view_details, :allowed_users).map { |u| u[:id] }

      expect(allowed_users).to contain_exactly(participant.id, another_participant.id)

      participant_group.update!(members_visibility_level: Group.visibility_levels[:owners])
      serializer =
        described_class.new(TopicView.new(pm.reload, participant), scope: Guardian.new(participant))
      allowed_users = serializer.as_json.dig(:topic_view_details, :allowed_users).map { |u| u[:id] }

      expect(allowed_users).to contain_exactly(participant.id, another_participant.id)
    end

    it "shows staff the direct participants retained when a regular participant invites a group" do
      participant = Fabricate(:user, trust_level: TrustLevel[1])
      another_participant = Fabricate(:user)
      group = Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone])
      group.add(another_participant)
      pm =
        Fabricate(
          :private_message_topic,
          user: participant,
          topic_allowed_users: [
            Fabricate.build(:topic_allowed_user, user: participant),
            Fabricate.build(:topic_allowed_user, user: another_participant),
          ],
        )

      expect(pm.invite_group(participant, group)).to eq(true)
      expect(pm.allowed_users).to contain_exactly(participant, another_participant)

      admin = Fabricate(:admin)
      serializer = described_class.new(TopicView.new(pm, admin), scope: Guardian.new(admin))
      allowed_users = serializer.as_json.dig(:topic_view_details, :allowed_users).map { |u| u[:id] }

      expect(allowed_users).to contain_exactly(participant.id, another_participant.id)
    end
  end

  describe "#reply_direct_usernames" do
    it "checks direct message eligibility independently of group membership visibility" do
      sender = Fabricate(:user, trust_level: TrustLevel[1])
      recipient = Fabricate(:user)
      direct_recipient = Fabricate(:user)
      group = Fabricate(:group, messageable_level: Group::ALIAS_LEVELS[:everyone])
      group.add(recipient)
      recipient.user_option.update!(allow_private_messages: false)
      pm =
        Fabricate(
          :private_message_topic,
          user: sender,
          topic_allowed_users:
            [sender, recipient, direct_recipient].map do |user|
              Fabricate.build(:topic_allowed_user, user: user)
            end,
        )
      expect(pm.invite_group(sender, group)).to eq(true)

      details =
        described_class.new(TopicView.new(pm, sender), scope: Guardian.new(sender)).as_json[
          :topic_view_details
        ]

      expect(details[:allowed_users].map { |user| user[:id] }).to contain_exactly(
        sender.id,
        recipient.id,
        direct_recipient.id,
      )
      expect(details[:reply_direct_usernames]).to contain_exactly(
        sender.username,
        direct_recipient.username,
      )

      expect(details[:reply_unavailable_usernames]).to contain_exactly(recipient.username)

      group.update!(members_visibility_level: Group.visibility_levels[:owners])
      details =
        described_class.new(TopicView.new(pm.reload, sender), scope: Guardian.new(sender)).as_json[
          :topic_view_details
        ]

      expect(details[:reply_direct_usernames]).to contain_exactly(
        sender.username,
        direct_recipient.username,
      )
      expect(details[:reply_unavailable_usernames]).to contain_exactly(recipient.username)

      recipient.user_option.update!(allow_private_messages: true)
      details =
        described_class.new(TopicView.new(pm.reload, sender), scope: Guardian.new(sender)).as_json[
          :topic_view_details
        ]
      expect(details[:reply_direct_usernames]).to include(recipient.username)
      expect(details[:reply_unavailable_usernames]).to be_empty
    end
  end

  describe "#can_permanently_delete" do
    let(:post) do
      Fabricate(:post).tap do |post|
        PostDestroyer.new(Discourse.system_user, post, context: "Automated testing").destroy
      end
    end

    before { SiteSetting.can_permanently_delete = true }

    it "is true for admins" do
      admin = Fabricate(:admin)

      serializer = described_class.new(TopicView.new(post.topic, admin), scope: Guardian.new(admin))
      expect(serializer.as_json.dig(:topic_view_details, :can_permanently_delete)).to eq(true)
    end

    it "is not present for moderators" do
      moderator = Fabricate(:moderator)

      serializer =
        described_class.new(TopicView.new(post.topic, moderator), scope: Guardian.new(moderator))
      expect(serializer.as_json.dig(:topic_view_details, :can_permanently_delete)).to eq(nil)
    end
  end

  describe "#can_delete" do
    before { SiteSetting.enable_category_group_moderation = true }

    it "is true for category moderators in their category" do
      user = Fabricate(:user, trust_level: TrustLevel[4])
      Group.user_trust_level_change!(user.id, user.trust_level)
      category = Fabricate(:category)
      topic = Fabricate(:topic, category:)
      Fabricate(:category_moderation_group, category:, group: user.groups.first)

      serializer = described_class.new(TopicView.new(topic, user), scope: Guardian.new(user))
      expect(serializer.as_json.dig(:topic_view_details, :can_delete)).to eq(true)
    end

    it "is false for regular users" do
      user = Fabricate(:user)
      topic = Fabricate(:topic)

      serializer = described_class.new(TopicView.new(topic, user), scope: Guardian.new(user))
      expect(serializer.as_json.dig(:topic_view_details, :can_delete)).to eq(nil)
    end
  end
end
