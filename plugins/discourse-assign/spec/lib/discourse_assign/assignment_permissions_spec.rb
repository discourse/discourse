# frozen_string_literal: true

RSpec.describe DiscourseAssign::AssignmentPermissions do
  fab!(:user)
  fab!(:assignee, :user)
  fab!(:post)
  fab!(:other_topic) { Fabricate(:topic, category: Fabricate(:category)) }

  before { SiteSetting.assign_enabled = true }

  describe ".assignable_user_ids" do
    it "includes human users without stored memberships when logged_in_users is allowed globally" do
      SiteSetting.assign_allowed_on_groups = Group::AUTO_GROUPS[:logged_in_users].to_s

      [post.topic, post, nil].each do |target|
        ids = described_class.assignable_user_ids(target, assigner: user)
        expect(ids.exists?(id: assignee.id)).to eq(true)
        expect(ids.exists?(id: Discourse.system_user.id)).to eq(false)
      end
    end

    it "limits category-scoped logged_in_users to the category and targetless searches" do
      SiteSetting.assign_allowed_on_groups = ""
      allow_group_to_assign_in_category(post.topic.category, Group[:logged_in_users])

      [post.topic, post, nil].each do |target|
        expect(
          described_class.assignable_user_ids(target, assigner: user).exists?(id: assignee.id),
        ).to eq(true)
      end
      expect(
        described_class.assignable_user_ids(other_topic, assigner: user).exists?(id: assignee.id),
      ).to eq(false)
    end

    it "retains explicit group restrictions" do
      group = Fabricate(:group)
      group.add(user)
      SiteSetting.assign_allowed_on_groups = group.id.to_s

      expect(described_class.assignable_user_ids(post.topic).exists?(id: user.id)).to eq(true)
      expect(described_class.assignable_user_ids(post.topic).exists?(id: assignee.id)).to eq(false)
    end
  end

  describe ".assignable_groups" do
    it "keeps logged_in_users out of group recipients even when scoped to a category" do
      allow_group_to_assign_in_category(post.topic.category, Group[:logged_in_users])

      [post.topic, nil].each do |target|
        expect(
          described_class.assignable_groups(target, assigner: user).exists?(
            id: Group::AUTO_GROUPS[:logged_in_users],
          ),
        ).to eq(false)
      end
    end
  end

  describe "assignment authorization" do
    it "allows authenticated users globally when logged_in_users is configured" do
      SiteSetting.assign_allowed_on_groups = Group::AUTO_GROUPS[:logged_in_users].to_s

      expect(user.guardian.can_assign_globally?).to eq(true)
      expect(user.guardian.can_assign?(post)).to eq(true)
      expect(Guardian.new.can_assign?).to eq(false)
      expect(Guardian.new.can_assign?(post.topic)).to eq(false)
    end

    it "allows authenticated users only in categories granting logged_in_users permission" do
      SiteSetting.assign_allowed_on_groups = ""
      allow_group_to_assign_in_category(post.topic.category, Group[:logged_in_users])

      expect(user.guardian.can_assign?).to eq(true)
      expect(user.guardian.can_assign_globally?).to eq(false)
      expect(user.guardian.can_assign?(post.topic)).to eq(true)
      expect(user.guardian.can_assign?(post)).to eq(true)
      expect(user.guardian.can_assign?(other_topic)).to eq(false)
      expect(Guardian.new.can_assign?(post.topic)).to eq(false)
    end
  end
end
