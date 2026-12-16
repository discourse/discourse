# frozen_string_literal: true

RSpec.describe DiscourseAssign::Visibility do
  fab!(:admin)
  fab!(:moderator)
  fab!(:author, :user)
  fab!(:participant, :user)
  fab!(:outsider, :user)
  fab!(:category_group, :group)
  fab!(:category_member) { Fabricate(:user, groups: [category_group]) }
  fab!(:private_category) { Fabricate(:private_category, group: category_group) }
  fab!(:restricted_topic) { Fabricate(:topic, category: private_category, user: author) }
  fab!(:private_message) { Fabricate(:private_message_topic, user: author, recipient: participant) }
  fab!(:whisper_group, :group)
  fab!(:whisperer) { Fabricate(:user, groups: [whisper_group]) }
  fab!(:hidden_viewer_group, :group)
  fab!(:hidden_viewer) { Fabricate(:user, groups: [hidden_viewer_group]) }
  fab!(:public_topic) { Fabricate(:topic, user: author) }

  let(:users) do
    [admin, moderator, author, participant, outsider, category_member, whisperer, hidden_viewer]
  end

  before do
    SiteSetting.whispers_allowed_groups = whisper_group.id.to_s
    SiteSetting.hidden_post_visible_groups = hidden_viewer_group.id.to_s
  end

  def expect_visibility_to_match_guardian(target)
    expect_visible_users_to_match_guardian(target, users)
  end

  def expect_visible_users_to_match_guardian(target, checked_users)
    visible_ids = described_class.visible_users(target).pluck(:id)

    mismatched =
      checked_users.filter_map do |user|
        sql_visible = visible_ids.include?(user.id)
        guardian_visible = user.guardian.can_see?(target)
        if sql_visible != guardian_visible
          "#{user.username}: sql=#{sql_visible} guardian=#{guardian_visible}"
        end
      end

    expect(mismatched).to be_empty
  end

  def expect_visible_topic_ids_to_match_guardian(target, checked_users = users)
    mismatched =
      checked_users.filter_map do |user|
        sql_visible =
          described_class.visible_topic_ids(user.guardian).pluck(:id).include?(target.id)
        guardian_visible = user.guardian.can_see_topic?(target)
        if sql_visible != guardian_visible
          "#{user.username}: sql=#{sql_visible} guardian=#{guardian_visible}"
        end
      end

    expect(mismatched).to be_empty
  end

  it "matches guardian visibility for a public topic" do
    expect_visibility_to_match_guardian(public_topic)
  end

  it "matches guardian visibility for a restricted category topic" do
    expect_visibility_to_match_guardian(restricted_topic)
  end

  it "matches guardian visibility for a private message" do
    expect_visibility_to_match_guardian(private_message)
  end

  it "matches guardian visibility for a regular post" do
    expect_visibility_to_match_guardian(Fabricate(:post, topic: public_topic, user: author))
  end

  it "matches guardian visibility for a whisper" do
    expect_visibility_to_match_guardian(
      Fabricate(:post, topic: public_topic, user: author, post_type: Post.types[:whisper]),
    )
  end

  it "matches guardian visibility for a hidden post" do
    expect_visibility_to_match_guardian(
      Fabricate(:post, topic: public_topic, user: author, hidden: true),
    )
  end

  it "matches guardian visibility for a post in a restricted category" do
    expect_visibility_to_match_guardian(Fabricate(:post, topic: restricted_topic, user: author))
  end

  it "matches guardian visibility for a post in a private message" do
    expect_visibility_to_match_guardian(Fabricate(:post, topic: private_message, user: author))
  end

  context "with category group moderation" do
    fab!(:moderation_group, :group)
    fab!(:moderated_member) { Fabricate(:user, groups: [category_group, moderation_group]) }
    fab!(:moderation_only_member) { Fabricate(:user, groups: [moderation_group]) }
    fab!(:hidden_post) { Fabricate(:post, topic: restricted_topic, user: author, hidden: true) }

    before do
      SiteSetting.enable_category_group_moderation = true
      CategoryModerationGroup.create!(category: private_category, group: moderation_group)
    end

    it "includes moderators who can see the category" do
      visible_ids = described_class.visible_users(hidden_post).pluck(:id)

      expect(visible_ids).to include(moderated_member.id)
      expect(moderated_member.guardian.can_see_post?(hidden_post)).to eq(true)
    end

    it "excludes moderators who cannot see the category" do
      expect(described_class.visible_users(restricted_topic).pluck(:id)).not_to include(
        moderation_only_member.id,
      )
      expect(moderation_only_member.guardian.can_see_topic?(restricted_topic)).to eq(false)
    end

    context "when the moderation group is an automatic group" do
      before do
        CategoryModerationGroup.create!(
          category: private_category,
          group: Group.find(Group::AUTO_GROUPS[:logged_in_users]),
        )
      end

      it "does not treat every logged-in user as a category moderator" do
        expect_visibility_to_match_guardian(hidden_post)
        expect_visibility_to_match_guardian(restricted_topic)
      end
    end
  end

  context "with a shared draft topic" do
    fab!(:shared_drafts_category, :category)
    fab!(:shared_draft_group, :group)
    fab!(:shared_draft_member) { Fabricate(:user, groups: [shared_draft_group]) }
    fab!(:shared_draft_topic) { Fabricate(:topic, category: shared_drafts_category, user: author) }

    before do
      SiteSetting.shared_drafts_category = shared_drafts_category.id
      SiteSetting.shared_drafts_allowed_groups = shared_draft_group.id.to_s
      Fabricate(:shared_draft, topic: shared_draft_topic, category: shared_drafts_category)
    end

    it "matches guardian topic visibility for a shared draft topic" do
      expect(shared_draft_member.guardian.can_see_topic?(shared_draft_topic)).to eq(true)
      expect(outsider.guardian.can_see_topic?(shared_draft_topic)).to eq(false)

      expect_visible_topic_ids_to_match_guardian(shared_draft_topic)
      expect_visible_users_to_match_guardian(shared_draft_topic, users + [shared_draft_member])
    end

    it "matches guardian topic visibility for a post in a shared draft topic" do
      post = Fabricate(:post, topic: shared_draft_topic, user: author)

      expect_visible_users_to_match_guardian(post, users + [shared_draft_member])
    end
  end

  context "with deleted targets" do
    fab!(:delete_all_group, :group)
    fab!(:delete_all_member) { Fabricate(:user, groups: [delete_all_group]) }
    fab!(:delete_all_category_member) do
      Fabricate(:user, groups: [delete_all_group, category_group])
    end
    fab!(:delete_all_pm_participant) { Fabricate(:user, groups: [delete_all_group]) }

    before { SiteSetting.delete_all_posts_and_topics_allowed_groups = delete_all_group.id.to_s }

    it "matches guardian visibility for a deleted topic in a restricted category" do
      topic = Fabricate(:topic, category: private_category, user: author)
      topic.trash!(admin)
      deleted_topic = Topic.with_deleted.find(topic.id)

      expect_visible_users_to_match_guardian(
        deleted_topic,
        [admin, author, outsider, category_member, delete_all_member, delete_all_category_member],
      )
    end

    it "matches guardian visibility for a deleted private message" do
      private_message.topic_allowed_users.create!(user: delete_all_pm_participant)
      private_message.trash!(admin)
      deleted_private_message = Topic.with_deleted.find(private_message.id)

      expect_visible_users_to_match_guardian(
        deleted_private_message,
        [admin, author, participant, outsider, delete_all_member, delete_all_pm_participant],
      )
    end
  end

  context "with a trashed post" do
    fab!(:deleting_leader) { Fabricate(:user, trust_level: TrustLevel[4]) }
    fab!(:other_leader) { Fabricate(:user, trust_level: TrustLevel[4]) }

    it "matches guardian visibility for a post its trust level 4 author deleted" do
      post = Fabricate(:post, topic: public_topic, user: deleting_leader)
      post.trash!(deleting_leader)
      trashed_post = Post.with_deleted.find(post.id)

      expect(deleting_leader.guardian.can_see_post?(trashed_post)).to eq(true)
      expect_visible_users_to_match_guardian(
        trashed_post,
        [admin, moderator, author, deleting_leader, other_leader, outsider],
      )
    end

    it "does not widen visibility for a trashed hidden post the deleter cannot see" do
      post = Fabricate(:post, topic: public_topic, user: author, hidden: true)
      post.trash!(deleting_leader)
      trashed_post = Post.with_deleted.find(post.id)

      expect(deleting_leader.guardian.can_see_post?(trashed_post)).to eq(false)
      expect_visible_users_to_match_guardian(
        trashed_post,
        [admin, moderator, author, deleting_leader, other_leader, outsider],
      )
    end

    it "does not widen visibility for a trashed whisper the deleter cannot see" do
      post = Fabricate(:post, topic: public_topic, user: author, post_type: Post.types[:whisper])
      post.trash!(deleting_leader)
      trashed_post = Post.with_deleted.find(post.id)

      expect(deleting_leader.guardian.can_see_post?(trashed_post)).to eq(false)
      expect_visible_users_to_match_guardian(
        trashed_post,
        [admin, moderator, author, deleting_leader, other_leader, outsider],
      )
    end
  end

  describe ".visible_to_all_users?" do
    it "is true for a public topic and its regular posts" do
      post = Fabricate(:post, topic: public_topic, user: author)

      expect(described_class.visible_to_all_users?(public_topic)).to eq(true)
      expect(described_class.visible_to_all_users?(post)).to eq(true)
    end

    it "is false for restricted targets" do
      whisper = Fabricate(:post, topic: public_topic, post_type: Post.types[:whisper])
      hidden_post = Fabricate(:post, topic: public_topic, hidden: true)
      trashed_post = Fabricate(:post, topic: public_topic, deleted_at: 1.minute.ago)

      expect(described_class.visible_to_all_users?(restricted_topic)).to eq(false)
      expect(described_class.visible_to_all_users?(private_message)).to eq(false)
      expect(described_class.visible_to_all_users?(whisper)).to eq(false)
      expect(described_class.visible_to_all_users?(hidden_post)).to eq(false)
      expect(described_class.visible_to_all_users?(trashed_post)).to eq(false)
    end
  end
end
