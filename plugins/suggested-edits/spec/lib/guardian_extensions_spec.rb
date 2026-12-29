# frozen_string_literal: true

RSpec.describe DiscourseSuggestedEdits::GuardianExtensions do
  fab!(:category)
  fab!(:tag)
  fab!(:suggest_group, :group)
  fab!(:review_group, :group)
  fab!(:suggester) { Fabricate(:user, groups: [suggest_group]) }
  fab!(:reviewer) { Fabricate(:user, groups: [review_group]) }
  fab!(:other_user, :user)
  fab!(:moderator)
  fab!(:admin)
  fab!(:post_author, :trust_level_1)
  fab!(:topic) { Fabricate(:topic, category: category, tags: [tag]) }
  fab!(:first_post) { Fabricate(:post, topic: topic, post_number: 1, user: post_author) }

  before do
    SiteSetting.suggested_edits_enabled = true
    SiteSetting.suggested_edits_suggest_groups = suggest_group.id.to_s
    SiteSetting.suggested_edits_review_groups = review_group.id.to_s
    SiteSetting.suggested_edits_included_categories = category.id.to_s
  end

  def hide_topic
    private_category = Fabricate(:private_category, group: Fabricate(:group))
    topic.update!(category: private_category)
    private_category
  end

  def close_edit_window
    SiteSetting.post_edit_time_limit = 1
    first_post.update_columns(created_at: 1.day.ago)
  end

  describe "#can_suggest_edit?" do
    def can_suggest?(user, post = first_post)
      Guardian.new(user).can_suggest_edit?(post)
    end

    it "is limited to the suggest groups" do
      expect(can_suggest?(suggester)).to eq(true)
      expect(can_suggest?(other_user)).to eq(false)
      expect(can_suggest?(nil)).to eq(false)

      SiteSetting.suggested_edits_suggest_groups = Group::AUTO_GROUPS[:logged_in_users].to_s
      expect(can_suggest?(other_user)).to eq(true)
      expect(can_suggest?(nil)).to eq(false)

      SiteSetting.suggested_edits_suggest_groups = ""
      expect(can_suggest?(admin)).to eq(true)
      expect(can_suggest?(moderator)).to eq(true)
      expect(can_suggest?(suggester)).to eq(false)
    end

    it "is limited to the included categories and tags" do
      SiteSetting.suggested_edits_included_categories = Fabricate(:category).id.to_s
      expect(can_suggest?(suggester)).to eq(false)

      SiteSetting.suggested_edits_included_tags = tag.name
      expect(can_suggest?(suggester)).to eq(true)

      SiteSetting.suggested_edits_included_categories = ""
      SiteSetting.suggested_edits_included_tags = ""
      expect(can_suggest?(suggester)).to eq(false)
    end

    it "returns false when the plugin is disabled" do
      SiteSetting.suggested_edits_enabled = false
      expect(can_suggest?(suggester)).to eq(false)
    end

    it "returns false when the post can't be written to" do
      first_post.update!(locked_by_id: moderator.id)
      expect(can_suggest?(suggester)).to eq(false)
    end

    it "returns false when the user cannot see the post" do
      private_category = hide_topic
      SiteSetting.suggested_edits_included_categories = "#{category.id}|#{private_category.id}"
      expect(can_suggest?(suggester, first_post.reload)).to eq(false)
    end
  end

  describe "#can_update_suggested_edit?" do
    fab!(:suggestion) { Fabricate(:suggested_edit, post: first_post, user: suggester) }

    it "returns true only for the suggestion author, whatever its status" do
      expect(suggester.guardian.can_update_suggested_edit?(suggestion)).to eq(true)
      expect(reviewer.guardian.can_update_suggested_edit?(suggestion)).to eq(false)
      expect(Guardian.new.can_update_suggested_edit?(suggestion)).to eq(false)

      suggestion.update!(status: :applied)
      expect(suggester.guardian.can_update_suggested_edit?(suggestion)).to eq(true)
    end

    it "returns false when the plugin is disabled" do
      SiteSetting.suggested_edits_enabled = false
      expect(suggester.guardian.can_update_suggested_edit?(suggestion)).to eq(false)
    end

    it "returns false when the user can no longer see the post" do
      hide_topic
      expect(suggester.guardian.can_update_suggested_edit?(suggestion.reload)).to eq(false)
    end
  end

  describe "#can_review_suggested_edits_in_topic_list?" do
    def can_review?(user)
      Guardian.new(user).can_review_suggested_edits_in_topic_list?
    end

    it "is limited to the review groups and admins" do
      expect(can_review?(reviewer)).to eq(true)
      expect(can_review?(admin)).to eq(true)
      expect(can_review?(suggester)).to eq(false)
      expect(can_review?(nil)).to eq(false)

      SiteSetting.suggested_edits_review_groups = Group::AUTO_GROUPS[:logged_in_users].to_s
      expect(can_review?(other_user)).to eq(true)
      expect(can_review?(nil)).to eq(false)

      SiteSetting.suggested_edits_review_groups = ""
      expect(can_review?(reviewer)).to eq(false)
      expect(can_review?(admin)).to eq(true)
    end

    it "returns false when the plugin is disabled" do
      SiteSetting.suggested_edits_enabled = false
      expect(can_review?(reviewer)).to eq(false)
      expect(can_review?(admin)).to eq(false)
    end
  end

  describe "#can_review_suggested_edits_for_post?" do
    def can_review?(user)
      Guardian.new(user).can_review_suggested_edits_for_post?(first_post)
    end

    it "is limited to reviewers and the post author" do
      expect(can_review?(reviewer)).to eq(true)
      expect(can_review?(post_author)).to eq(true)
      expect(can_review?(suggester)).to eq(false)
      expect(can_review?(nil)).to eq(false)
    end

    it "returns false when the plugin is disabled" do
      SiteSetting.suggested_edits_enabled = false
      expect(can_review?(reviewer)).to eq(false)
      expect(can_review?(post_author)).to eq(false)
    end

    it "returns false when the user cannot see the post" do
      hide_topic
      first_post.reload
      expect(can_review?(reviewer)).to eq(false)
      expect(can_review?(post_author)).to eq(false)
    end
  end

  describe "#suggested_edits_post_writable?" do
    def writable?(user, post = first_post)
      user.guardian.suggested_edits_post_writable?(post)
    end

    it "returns true only for the first post" do
      expect(writable?(suggester)).to eq(true)
      expect(writable?(suggester, nil)).to eq(false)
      expect(writable?(admin, Fabricate(:post, topic: topic, post_number: 2))).to eq(false)
    end

    it "returns true only for staff when the post is staff-locked" do
      first_post.update!(locked_by_id: moderator.id)
      expect(writable?(suggester)).to eq(false)
      expect(writable?(moderator)).to eq(true)
      expect(writable?(admin)).to eq(true)
    end

    it "returns false for a silenced user" do
      suggester.update!(silenced_till: 1.year.from_now)
      expect(writable?(suggester)).to eq(false)
    end

    it "returns false when the topic is archived" do
      topic.update!(archived: true)
      expect(writable?(admin, first_post.reload)).to eq(false)
    end

    it "returns false for a deleted post or topic, even for staff who can see them" do
      first_post.trash!
      expect(writable?(admin)).to eq(false)

      first_post.recover!
      first_post.topic.trash!
      expect(writable?(admin)).to eq(false)
    end

    it "returns false for raw HTML and email posts, even for admins" do
      first_post.update_columns(cook_method: Post.cook_methods[:raw_html])
      expect(writable?(admin)).to eq(false)

      first_post.update_columns(cook_method: Post.cook_methods[:email])
      expect(writable?(admin)).to eq(false)
    end
  end

  describe "#can_apply_suggested_edit? and #can_reword_suggested_edit?" do
    fab!(:suggestion) { Fabricate(:suggested_edit, post: first_post, user: suggester) }
    fab!(:own_suggestion) { Fabricate(:suggested_edit, post: first_post, user: post_author) }

    it "lets reviewers do both, even to their own suggestion on a post they can't edit" do
      expect(reviewer.guardian.can_edit_post?(first_post)).to eq(false)
      expect(reviewer.guardian.can_apply_suggested_edit?(suggestion)).to eq(true)
      expect(reviewer.guardian.can_reword_suggested_edit?(suggestion)).to eq(true)

      suggestion.update!(user: reviewer)
      expect(reviewer.guardian.can_apply_suggested_edit?(suggestion)).to eq(true)
    end

    it "lets post authors reword, or approve their own, only while they can edit the post" do
      Group.user_trust_level_change!(post_author.id, post_author.trust_level)
      guardian = User.find(post_author.id).guardian
      expect(guardian.can_reword_suggested_edit?(suggestion)).to eq(true)
      expect(guardian.can_apply_suggested_edit?(own_suggestion)).to eq(true)

      close_edit_window
      [suggestion, own_suggestion].each(&:reload)
      expect(guardian.can_reword_suggested_edit?(suggestion)).to eq(false)
      expect(guardian.can_apply_suggested_edit?(own_suggestion)).to eq(false)
      expect(guardian.can_apply_suggested_edit?(suggestion)).to eq(true)
    end

    it "returns false on a post the reviewer cannot write to" do
      first_post.update!(locked_by_id: moderator.id)
      expect(reviewer.guardian.can_reword_suggested_edit?(suggestion)).to eq(false)
      expect(reviewer.guardian.can_apply_suggested_edit?(suggestion)).to eq(false)
    end

    it "returns false for users who cannot review" do
      expect(suggester.guardian.can_reword_suggested_edit?(suggestion)).to eq(false)
      expect(suggester.guardian.can_apply_suggested_edit?(suggestion)).to eq(false)
    end
  end
end
