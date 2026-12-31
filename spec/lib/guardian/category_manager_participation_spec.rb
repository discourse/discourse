# frozen_string_literal: true

RSpec.describe Guardian do
  fab!(:user)
  fab!(:admin)
  fab!(:private_group, :group)
  fab!(:category) { Fabricate(:private_category, group: private_group, permission_type: 1) }
  fab!(:child) { Fabricate(:private_category, group: private_group, parent_category: category) }
  fab!(:other) { Fabricate(:private_category, group: private_group) }
  fab!(:topic) { Fabricate(:topic, category:) }
  fab!(:other_topic) { Fabricate(:topic, category: other) }

  let(:manage) { Category::ACL_PERMISSIONS.manage_private_spaces }
  let(:moderate) { Category::ACL_PERMISSIONS.moderate }
  let(:guardian) { Guardian.new(user.reload) }

  before do
    Group.user_trust_level_change!(user.id, user.trust_level)
    SiteSetting.enable_category_moderation_acl = true
    SiteSetting.max_category_nesting = 3
  end

  def grant(target, permission, cascade: false)
    AccessControlList::Apply.call(
      guardian: admin.guardian,
      params: {
        acl_target_type: "Category",
        acl_target_id: target.id,
        acl_entries: [{ type: :user, id: user.id, permission:, apply_to_children: cascade }],
        source: "core",
        initial_owner_user_id: Discourse::SYSTEM_USER_ID,
      },
    )
  end

  it "grants no category participation without a grant" do
    expect(guardian.can_create_topic_on_category?(category)).to eq(false)
    expect(guardian.can_create_post?(topic)).to eq(false)
    expect(guardian.can_post_in_category?(category)).to eq(false)
  end

  context "with an effective manage grant and no category group" do
    before { grant(category, manage) }

    it "can start topics and reply in the managed category only" do
      expect(guardian.can_create_topic_on_category?(category)).to eq(true)
      expect(guardian.can_create_post?(topic)).to eq(true)
      expect(guardian.can_post_in_category?(category)).to eq(true)

      expect(guardian.can_create_topic_on_category?(other)).to eq(false)
      expect(guardian.can_create_post?(other_topic)).to eq(false)
      expect(guardian.can_post_in_category?(child)).to eq(false)
    end

    it "is never marked as staff" do
      expect(guardian.is_staff?).to eq(false)
      expect(guardian.is_admin?).to eq(false)
    end

    it "exposes full permission in the category scopes and Site payload" do
      expect(Category.topic_create_allowed(guardian).pluck(:id)).to include(category.id)
      expect(Category.topic_create_allowed(guardian).pluck(:id)).not_to include(other.id)
      expect(Category.post_create_allowed(guardian).pluck(:id)).to include(category.id)
      expect(Category.set_permission!(guardian, category).permission).to eq(
        CategoryGroup.permission_types[:full],
      )

      site_category = Site.new(guardian).categories.find { |c| c[:id] == category.id }
      expect(site_category[:permission]).to eq(CategoryGroup.permission_types[:full])
    end

    it "keeps a filtered category query independent of the Guardian's cached reach" do
      expect(Category.where(id: other.id).post_create_allowed(guardian)).to be_empty
      expect(guardian.can_post_in_category?(category)).to eq(true)
      expect(
        Category
          .where(id: [other.id, category.id])
          .secured(guardian)
          .topic_create_allowed(guardian),
      ).to contain_exactly(category)
    end

    it "can actually create a topic and a reply" do
      created =
        PostCreator.create!(
          user,
          title: "A topic by a scoped manager",
          raw: "This topic is created without a category group",
          category: category.id,
        )
      expect(created.topic.category_id).to eq(category.id)

      reply = PostCreator.create!(user, topic_id: topic.id, raw: "A reply by a scoped manager")
      expect(reply).to be_persisted
    end

    it "can still reply to a closed topic like a category moderator" do
      topic.update!(closed: true)

      expect(Guardian.new(user.reload).can_create_post_on_topic?(topic)).to eq(true)
    end

    it "excludes native-only checks for boundary-crossing callers" do
      expect(guardian.can_natively_post_in_category?(category)).to eq(false)
      expect(Category.post_create_allowed(guardian, managers: false).pluck(:id)).not_to include(
        category.id,
      )

      private_group.add(user)
      expect(Guardian.new(user.reload).can_natively_post_in_category?(category)).to eq(true)
    end

    it "does not give uncategorized access staff would not otherwise need" do
      SiteSetting.allow_uncategorized_topics = false
      uncategorized = Category.find(SiteSetting.uncategorized_category_id)

      expect(guardian.can_create_topic_on_category?(uncategorized)).to eq(false)
    end

    it "does not bypass the global topic creation groups" do
      SiteSetting.create_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]

      expect(guardian.can_create_topic_on_category?(category)).to eq(false)
    end

    it "stops when revoked or when the feature is disabled" do
      SiteSetting.enable_category_moderation_acl = false

      expect(Guardian.new(user.reload).can_create_post?(topic)).to eq(false)
    end
  end

  it "follows inheritance to child categories" do
    grant(category, manage, cascade: true)

    expect(guardian.can_create_topic_on_category?(child)).to eq(true)
  end

  it "is not granted by the lower moderate tier" do
    grant(category, moderate, cascade: true)

    expect(guardian.can_create_topic_on_category?(category)).to eq(false)
    expect(guardian.can_create_post?(topic)).to eq(false)
  end

  it "does not let a restricted-only ACL grant widen anonymous access" do
    grant(category, manage)

    expect(Guardian.new.can_create_post?(topic)).to eq(false)
  end
end
