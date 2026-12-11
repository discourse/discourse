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

    it "does not grant anything to staff or the owner permission" do
      expect(Guardian.new(admin).can_manage_category_private_space?(root)).to eq(false)

      grant(root, Category::ACL_PERMISSIONS.owner)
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
end
