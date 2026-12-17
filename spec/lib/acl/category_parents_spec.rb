# frozen_string_literal: true

RSpec.describe Acl::CategoryParents do
  fab!(:admin)
  fab!(:parent, :category)
  fab!(:child) { Fabricate(:category, parent_category: parent) }
  fab!(:group)
  fab!(:member, :user)
  fab!(:direct, :user)

  before do
    SiteSetting.enable_category_moderation_acl = true
    group.add(member)
  end

  def apply(category, entries)
    AccessControlList::Apply.call(
      guardian: admin.guardian,
      params: {
        acl_target_type: "Category",
        acl_target_id: category.id,
        acl_entries: entries,
        source: "core",
        initial_owner_user_id: Discourse::SYSTEM_USER_ID,
      },
    )
  end

  def can?(user, category, permission = "moderate")
    user.reload.guardian.has_acl_permission?(category, permission)
  end

  it "only passes down grants marked to apply to children, for groups and users alike" do
    apply(
      parent,
      [
        { type: :group, id: group.id, permission: "moderate", apply_to_children: true },
        { type: :user, id: direct.id, permission: "manage_private_spaces" },
      ],
    )

    expect(can?(member, parent)).to eq(true)
    expect(can?(member, child)).to eq(true)
    expect(can?(direct, parent, "manage_private_spaces")).to eq(true)
    expect(can?(direct, child, "manage_private_spaces")).to eq(false)
  end

  it "keeps grants local by default" do
    apply(parent, [{ type: :group, id: group.id, permission: "moderate" }])

    expect(can?(member, parent)).to eq(true)
    expect(can?(member, child)).to eq(false)
  end

  it "applies to children created after the grant" do
    apply(parent, [{ type: :group, id: group.id, permission: "moderate", apply_to_children: true }])
    future_child = Fabricate(:category, parent_category: parent)

    expect(can?(member, future_child)).to eq(true)
    expect(Category.with_acl_permission(member.reload.guardian, "moderate").ids).to contain_exactly(
      parent.id,
      child.id,
      future_child.id,
    )
  end

  it "lets a nearer grant override an inherited one and restores it on removal" do
    apply(
      parent,
      [
        {
          type: :user,
          id: member.id,
          permission: "manage_private_spaces",
          apply_to_children: true,
        },
      ],
    )
    apply(child, [{ type: :user, id: member.id, permission: "moderate" }])

    expect(can?(member, child, "moderate")).to eq(true)
    expect(can?(member, child, "manage_private_spaces")).to eq(false)

    apply(child, [])

    expect(can?(member, child, "manage_private_spaces")).to eq(true)
  end

  it "never passes ownership down" do
    apply(parent, [{ type: :group, id: group.id, permission: "moderate", apply_to_children: true }])

    expect(can?(Discourse.system_user, parent, Acl::Permissions::OWNER)).to eq(true)
    expect(can?(Discourse.system_user, child, Acl::Permissions::OWNER)).to eq(false)
  end

  it "does not inherit while category moderation ACLs are disabled" do
    apply(parent, [{ type: :group, id: group.id, permission: "moderate", apply_to_children: true }])
    SiteSetting.enable_category_moderation_acl = false

    expect(Acl::Inheritance.can_inherit_grants?(Category)).to eq(false)
  end
end
