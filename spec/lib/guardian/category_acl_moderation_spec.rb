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

  before { SiteSetting.enable_category_group_moderation = true }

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

  describe "category ACL permission hierarchy" do
    it "orders moderate below manage_private_spaces" do
      expect(Category.acl_permissions_granting("moderate")).to eq(
        %w[moderate manage_private_spaces],
      )
      expect(Category.acl_permissions_granting("manage_private_spaces")).to eq(
        %w[manage_private_spaces],
      )
    end

    it "rejects unknown permissions" do
      expect { Category.acl_permissions_granting("edit") }.to raise_error(ArgumentError)
    end
  end

  describe "category ACL moderation grants" do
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

    it "does not apply when category group moderation is disabled" do
      grant(category, "moderate", user:)
      SiteSetting.enable_category_group_moderation = false

      expect(moderating?(user, category)).to eq(false)
    end

    it "adds no ACL ids for anonymous users" do
      grant(category, "moderate", user:)

      guardian = Guardian.new
      expect(guardian.category_acl_moderation_ids).to eq([])
    end

    it "keeps the scope limited to legacy groups when the feature is disabled" do
      grant(other_category, "moderate", user:)
      Fabricate(:category_moderation_group, category:, group:)
      group.add(user)
      SiteSetting.enable_category_group_moderation = false

      guardian = guardian_for(user)
      expect(guardian.category_acl_moderation_ids).to eq([])
      expect(guardian.category_group_moderator_scope.pluck(:id)).to eq([category.id])
    end

    it "does not change ordinary category access" do
      grant(private_category, "manage_private_spaces", user:)

      guardian = guardian_for(user)
      expect(guardian.can_see_category?(private_category)).to eq(false)
      expect(guardian.can_see_category?(category)).to eq(true)
      expect(guardian.can_edit_category?(category)).to eq(false)
    end
  end

  describe "legacy moderation groups" do
    before { Fabricate(:category_moderation_group, category:, group:) }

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

    it "combine with ACL grants on other categories" do
      group.add(user)
      grant(other_category, "moderate", user:)

      expect(guardian_for(user).category_group_moderator_scope.pluck(:id)).to contain_exactly(
        category.id,
        other_category.id,
      )
    end
  end
end
