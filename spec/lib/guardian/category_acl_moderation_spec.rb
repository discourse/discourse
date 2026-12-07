# frozen_string_literal: true

RSpec.describe Guardian do
  fab!(:user)
  fab!(:other_user, :user)
  fab!(:group)
  fab!(:other_group, :group)
  fab!(:category)
  fab!(:other_category, :category)
  fab!(:subcategory) { Fabricate(:category, parent_category: category) }
  fab!(:private_category) { Fabricate(:private_category, group: other_group) }

  def grant(target, permission, user: nil, group: nil)
    acl = AccessControlList.find_or_initialize_by(target:, permission:, source: "core")
    acl.allowed_user_ids |= [user.id] if user
    acl.allowed_group_ids |= [group.id] if group
    acl.save!
  end

  def guardian_for(user)
    User.find(user.id).guardian
  end

  def moderating?(user, category)
    guardian_for(user).is_category_group_moderator?(category)
  end

  describe "category ACL moderation grants" do
    before { SiteSetting.enable_category_moderation_acl = true }

    it "lets a directly granted user moderate the category" do
      grant(category, "moderate", user:)

      expect(moderating?(user, category)).to eq(true)
      expect(moderating?(other_user, category)).to eq(false)
    end

    it "lets a member of a granted group moderate the category" do
      grant(category, "moderate", group:)
      group.add(user)

      expect(moderating?(user, category)).to eq(true)
      expect(moderating?(other_user, category)).to eq(false)
    end

    it "treats manage_private_spaces as implying moderate" do
      grant(category, "manage_private_spaces", user:)

      expect(moderating?(user, category)).to eq(true)
    end

    it "does not treat moderate as implying manage_private_spaces" do
      grant(category, "moderate", user:)

      expect(guardian_for(user).has_acl_permission?(category, "manage_private_spaces")).to eq(false)
    end

    it "is isolated to the category it is granted on" do
      grant(category, "moderate", user:)

      expect(moderating?(user, other_category)).to eq(false)
      expect(guardian_for(user).moderated_category_ids).to contain_exactly(category.id)
    end

    it "is not inherited by subcategories" do
      grant(category, "moderate", user:)

      expect(moderating?(user, subcategory)).to eq(false)
    end

    it "does not inherit upwards from subcategories" do
      grant(subcategory, "moderate", user:)

      expect(moderating?(user, category)).to eq(false)
      expect(moderating?(user, subcategory)).to eq(true)
    end

    it "combines overlapping direct, group, and permission-level grants" do
      group.add(user)
      grant(category, "moderate", user:)
      grant(category, "moderate", group:)
      grant(category, "manage_private_spaces", user:)
      grant(other_category, "manage_private_spaces", group:)

      guardian = guardian_for(user)
      expect(guardian.moderated_category_ids).to contain_exactly(category.id, other_category.id)
      expect(guardian.category_group_moderator_scope.pluck(:id)).to contain_exactly(
        category.id,
        other_category.id,
      )
    end

    it "applies when the legacy category group moderation setting is off" do
      SiteSetting.enable_category_group_moderation = false
      grant(category, "moderate", user:)

      guardian = guardian_for(user)
      expect(moderating?(user, category)).to eq(true)
      expect(guardian.moderated_category_ids).to contain_exactly(category.id)
      expect(guardian.category_group_moderator_scope.pluck(:id)).to eq([category.id])
    end

    it "is ignored when the ACL setting is off, even with legacy moderation on" do
      SiteSetting.enable_category_group_moderation = true
      SiteSetting.enable_category_moderation_acl = false
      grant(category, "moderate", user:)

      guardian = guardian_for(user)
      expect(moderating?(user, category)).to eq(false)
      expect(guardian.category_acl_moderation_ids).to eq([])
      expect(guardian.moderated_category_ids).to be_empty
      expect(guardian.category_group_moderator_scope.pluck(:id)).to eq([])
    end

    it "adds no ACL ids for anonymous users" do
      SiteSetting.enable_category_group_moderation = true
      grant(category, "moderate", user:)

      guardian = Guardian.new
      expect(guardian.category_acl_moderation_ids).to eq([])
      expect(guardian.moderated_category_ids).to be_empty
    end

    it "keeps the scope limited to legacy groups when the ACL setting is off" do
      SiteSetting.enable_category_group_moderation = true
      SiteSetting.enable_category_moderation_acl = false
      grant(other_category, "moderate", user:)
      Fabricate(:category_moderation_group, category:, group:)
      group.add(user)

      guardian = guardian_for(user)
      expect(guardian.category_acl_moderation_ids).to eq([])
      expect(guardian.category_group_moderator_scope.pluck(:id)).to eq([category.id])
    end

    it "keeps the legacy scope when the ACL setting is off and legacy moderation is off" do
      SiteSetting.enable_category_group_moderation = false
      SiteSetting.enable_category_moderation_acl = false
      Fabricate(:category_moderation_group, category:, group:)
      group.add(user)

      guardian = guardian_for(user)
      expect(guardian.moderated_category_ids).to be_empty
      expect(guardian.category_group_moderator_scope.pluck(:id)).to eq([category.id])
    end

    it "does not change ordinary category access" do
      SiteSetting.enable_category_group_moderation = true
      grant(private_category, "manage_private_spaces", user:)

      guardian = guardian_for(user)
      expect(guardian.can_see_category?(private_category)).to eq(false)
      expect(guardian.can_see_category?(category)).to eq(true)
      expect(guardian.can_edit_category?(category)).to eq(false)
    end
  end

  describe "legacy moderation groups" do
    before do
      SiteSetting.enable_category_group_moderation = true
      Fabricate(:category_moderation_group, category:, group:)
    end

    it "still grant moderation" do
      group.add(user)

      expect(moderating?(user, category)).to eq(true)
      expect(guardian_for(user).category_group_moderator_scope.pluck(:id)).to eq([category.id])
    end

    it "do not grant any ACL permission" do
      group.add(user)

      guardian = guardian_for(user)
      expect(guardian.has_acl_permission?(category, "moderate")).to eq(false)
      expect(guardian.has_acl_permission?(category, "manage_private_spaces")).to eq(false)
    end

    it "are unaffected by the ACL setting being on or off" do
      group.add(user)

      SiteSetting.enable_category_moderation_acl = false
      expect(guardian_for(user).moderated_category_ids).to contain_exactly(category.id)

      SiteSetting.enable_category_moderation_acl = true
      expect(guardian_for(user).moderated_category_ids).to contain_exactly(category.id)
    end

    it "grant nothing when legacy moderation is off and only the ACL setting is on" do
      group.add(user)
      SiteSetting.enable_category_group_moderation = false
      SiteSetting.enable_category_moderation_acl = true

      guardian = guardian_for(user)
      expect(moderating?(user, category)).to eq(false)
      expect(guardian.moderated_category_ids).to be_empty
      expect(guardian.category_group_moderator_scope.pluck(:id)).to be_empty
    end

    it "combine with ACL grants on other categories" do
      SiteSetting.enable_category_moderation_acl = true
      group.add(user)
      grant(other_category, "moderate", user:)

      expect(guardian_for(user).category_group_moderator_scope.pluck(:id)).to contain_exactly(
        category.id,
        other_category.id,
      )
    end
  end
end
