# frozen_string_literal: true

RSpec.describe Guardian do
  describe "#can_manage_category_private_space?" do
    fab!(:user)
    fab!(:admin)

    before do
      SiteSetting.enable_category_moderation_acl = true
      SiteSetting.max_category_nesting = 3
    end

    let!(:root) { Fabricate(:category) }
    let!(:child) { Fabricate(:category, parent_category: root) }
    let!(:outside) { Fabricate(:category) }

    let(:guardian) { Guardian.new(user.reload) }
    let(:manage) { Category::ACL_PERMISSIONS.manage_private_spaces }
    let(:moderate) { Category::ACL_PERMISSIONS.moderate }

    def grant(category, permission, cascade: false)
      AccessControlList::Apply.call(
        guardian: admin.guardian,
        params: {
          acl_target_type: "Category",
          acl_target_id: category.id,
          acl_entries: [{ type: :user, id: user.id, permission:, apply_to_children: cascade }],
          source: "core",
          initial_owner_user_id: Discourse::SYSTEM_USER_ID,
        },
      )
    end

    it "allows the assigned category but not a descendant that is not inherited" do
      grant(root, manage)

      expect(guardian.can_manage_category_private_space?(root)).to eq(true)
      expect(guardian.can_manage_category_private_space?(child)).to eq(false)
    end

    it "allows an inheriting descendant but not categories outside the scope" do
      grant(root, manage, cascade: true)

      expect(guardian.can_manage_category_private_space?(child)).to eq(true)
      expect(guardian.can_manage_category_private_space?(outside)).to eq(false)
    end

    it "does not treat the lower tier as management" do
      grant(root, moderate, cascade: true)

      expect(guardian.can_manage_category_private_space?(root)).to eq(false)
      expect(guardian.can_manage_category_private_space?(child)).to eq(false)
    end

    it "uses the effective level after a local override" do
      grant(root, manage, cascade: true)
      grant(child, moderate)

      expect(guardian.can_manage_category_private_space?(child)).to eq(false)
    end

    it "grants admins management through the mandatory role" do
      expect(admin.guardian.can_manage_category_private_space?(root)).to eq(true)
      expect(Fabricate(:moderator).guardian.can_manage_category_private_space?(root)).to eq(false)
    end

    it "does not treat ownership as management" do
      Fabricate(:access_control_list_with_users, target: root, permission: "owner", users: [user])

      expect(guardian.can_manage_category_private_space?(root)).to eq(false)
    end

    it "is false when the feature is disabled" do
      grant(root, manage)
      SiteSetting.enable_category_moderation_acl = false

      expect(guardian.can_manage_category_private_space?(root)).to eq(false)
    end

    it "is false for anonymous users and blank categories" do
      grant(root, manage)

      expect(Guardian.new.can_manage_category_private_space?(root)).to eq(false)
      expect(guardian.can_manage_category_private_space?(nil)).to eq(false)
    end
  end

  describe "#can_create_private_subcategory?" do
    fab!(:user)
    fab!(:admin)
    fab!(:root, :category)
    fab!(:child) { Fabricate(:category, parent_category: root) }

    let(:guardian) { Guardian.new(user.reload) }
    let(:manage) { Category::ACL_PERMISSIONS.manage_private_spaces }
    let(:moderate) { Category::ACL_PERMISSIONS.moderate }

    before do
      SiteSetting.enable_category_moderation_acl = true
      SiteSetting.max_category_nesting = 3
    end

    def grant(category, permission, cascade:, type: :user, id: user.id)
      AccessControlList::Apply.call(
        guardian: admin.guardian,
        params: {
          acl_target_type: "Category",
          acl_target_id: category.id,
          acl_entries: [{ type:, id:, permission:, apply_to_children: cascade }],
          source: "core",
          initial_owner_user_id: Discourse::SYSTEM_USER_ID,
        },
      )
    end

    it "allows a propagating grant on the category and its descendants" do
      grant(root, manage, cascade: true)

      expect(guardian.can_create_private_subcategory?(root)).to eq(true)
      expect(guardian.can_create_private_subcategory?(child)).to eq(true)
    end

    it "denies a grant that does not propagate without affecting management" do
      grant(root, manage, cascade: false)

      expect(guardian.can_create_private_subcategory?(root)).to eq(false)
      expect(guardian.can_manage_category_private_space?(root)).to eq(true)
    end

    it "allows an inherited grant behind a closer one that does not propagate" do
      grant(root, manage, cascade: true)
      grant(child, manage, cascade: false)

      expect(guardian.can_create_private_subcategory?(child)).to eq(true)
    end

    it "denies when the new child would only inherit moderation" do
      grant(root, moderate, cascade: true)
      grant(child, manage, cascade: false)

      expect(guardian.can_manage_category_private_space?(child)).to eq(true)
      expect(guardian.can_create_private_subcategory?(child)).to eq(false)
    end

    it "denies when the category itself is not managed" do
      grant(root, manage, cascade: true)
      grant(child, moderate, cascade: false)

      expect(guardian.can_create_private_subcategory?(child)).to eq(false)
    end

    it "follows propagation for group grants" do
      group = Fabricate(:group, users: [user])
      grant(root, manage, cascade: true, type: :group, id: group.id)
      grant(child, manage, cascade: false, type: :group, id: Fabricate(:group, users: [user]).id)

      expect(guardian.can_create_private_subcategory?(root)).to eq(true)
      expect(guardian.can_create_private_subcategory?(child)).to eq(true)
    end

    it "allows admins through their mandatory role" do
      expect(admin.guardian.can_create_private_subcategory?(root)).to eq(true)
      expect(Fabricate(:moderator).guardian.can_create_private_subcategory?(root)).to eq(false)
    end

    it "is false when disabled, anonymous or without a category" do
      grant(root, manage, cascade: true)

      expect(Guardian.new.can_create_private_subcategory?(root)).to eq(false)
      expect(guardian.can_create_private_subcategory?(nil)).to eq(false)

      SiteSetting.enable_category_moderation_acl = false
      expect(Guardian.new(user).can_create_private_subcategory?(root)).to eq(false)
    end
  end
end
