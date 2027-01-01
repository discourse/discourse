# frozen_string_literal: true

RSpec.describe Acl::CategoryReach do
  fab!(:admin)
  fab!(:member, :user)
  fab!(:group)
  fab!(:readable_group, :group)
  fab!(:hidden_group, :group)
  before_all { SiteSetting.max_category_nesting = 3 }

  fab!(:top) { Fabricate(:private_category, group: hidden_group) }
  fab!(:middle) { Fabricate(:private_category, group: hidden_group, parent_category: top) }
  fab!(:leaf) { Fabricate(:private_category, group: hidden_group, parent_category: middle) }
  fab!(:sibling) { Fabricate(:private_category, group: hidden_group, parent_category: top) }

  before do
    SiteSetting.enable_category_moderation_acl = true
    SiteSetting.enable_category_group_moderation = false
    group.add(member)
    readable_group.add(member)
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

  def grant(category, permission = "moderate", cascade: false, user: member)
    apply(category, [{ type: :user, id: user.id, permission:, apply_to_children: cascade }])
  end

  def guardian
    User.find(member.id).guardian
  end

  def readable(*categories)
    categories.each do |category|
      CategoryGroup.create!(
        category:,
        group: readable_group,
        permission_type: CategoryGroup.permission_types[:readonly],
      )
    end
  end

  def reviewable_in(category)
    post = Fabricate(:post, topic: Fabricate(:topic, category:))
    Fabricate(:reviewable_flagged_post, target: post, topic: post.topic, category:)
  end

  it "reaches a local grant on a top-level category without reading anything else" do
    grant(top)

    expect(guardian.category_acl_moderation_ids).to eq([top.id])
    expect(guardian.secure_category_ids).to include(top.id)
    expect(guardian.secure_category_ids).not_to include(middle.id, leaf.id, sibling.id)
  end

  it "reaches a cascading grant through descendants, including grandchildren" do
    grant(top, cascade: true)

    expect(guardian.category_acl_moderation_ids).to contain_exactly(
      top.id,
      middle.id,
      leaf.id,
      sibling.id,
    )
    expect(guardian.can_see_category?(leaf)).to eq(true)
  end

  it "limits management reach to manage_private_spaces grants under reachable parents" do
    grant(top, "moderate", cascade: true)
    grant(middle, "manage_private_spaces")
    grant(sibling, "manage_private_spaces")
    readable(sibling)

    reach = Acl::CategoryReach.new(member, readable_ids: guardian.send(:base_secure_category_ids))
    expect(reach.moderation_ids).to include(top.id, middle.id, sibling.id)
    expect(reach.manage_private_space_ids).to contain_exactly(middle.id, sibling.id)
  end

  it "runs the shared grant query once per resolver and not across resolvers" do
    grant(top, "manage_private_spaces", cascade: true)
    readable_ids = guardian.send(:base_secure_category_ids)
    reach = Acl::CategoryReach.new(member, readable_ids:)

    queries =
      track_sql_queries do
        reach.moderation_ids
        reach.manage_private_space_ids
        reach.moderation_ids
      end
    expect(queries.grep(/access_control_lists/).size).to eq(1)

    fresh_queries =
      track_sql_queries { Acl::CategoryReach.new(member, readable_ids:).moderation_ids }
    expect(fresh_queries.grep(/access_control_lists/).size).to eq(1)
  end

  it "does not reach a grant under an unreadable parent" do
    grant(middle)

    expect(guardian.category_acl_moderation_ids).to eq([])
    expect(guardian.can_see_category?(middle)).to eq(false)
  end

  it "does not reach a grant under an unreadable grandparent" do
    readable(middle)
    grant(leaf)

    expect(guardian.category_acl_moderation_ids).to eq([])
    expect(guardian.can_see_category?(leaf)).to eq(false)
  end

  it "reaches a grant when every ancestor is ordinarily readable" do
    readable(top, middle)
    grant(leaf)

    expect(guardian.category_acl_moderation_ids).to eq([leaf.id])
    expect(guardian.can_see_category?(leaf)).to eq(true)
  end

  it "reaches a grant under a public parent" do
    public_parent = Fabricate(:category)
    restricted = Fabricate(:private_category, group: hidden_group, parent_category: public_parent)
    grant(restricted)

    expect(guardian.category_acl_moderation_ids).to eq([restricted.id])
  end

  it "reaches a grant through ancestors that are only visited through grants" do
    grant(top, cascade: true)
    grant(leaf, "manage_private_spaces")

    expect(guardian.category_acl_moderation_ids).to include(top.id, leaf.id)
  end

  it "never elevates an ancestor or sibling of a granted category" do
    readable(top)
    grant(middle)

    expect(guardian.category_acl_moderation_ids).to eq([middle.id])
    expect(guardian.is_category_group_moderator?(top)).to eq(false)
    expect(guardian.is_category_group_moderator?(sibling)).to eq(false)
    expect(guardian.can_see_category?(sibling)).to eq(false)
  end

  it "lets a direct role override an inherited one and restores it on removal" do
    grant(top, "manage_private_spaces", cascade: true)
    grant(middle, "moderate")

    expect(guardian.has_acl_permission?(middle, "moderate")).to eq(true)
    expect(guardian.has_acl_permission?(middle, "manage_private_spaces")).to eq(false)
    expect(guardian.category_acl_moderation_ids).to include(middle.id)

    apply(middle, [])

    expect(guardian.has_acl_permission?(middle, "manage_private_spaces")).to eq(true)
    expect(guardian.category_acl_moderation_ids).to include(middle.id)
  end

  it "ignores ownership" do
    Fabricate(:access_control_list_with_users, target: top, permission: "owner", users: [member])

    expect(guardian.is_acl_owner?(top)).to eq(true)
    expect(guardian.category_acl_moderation_ids).to eq([])
  end

  it "fails closed on a cycle" do
    grant(top, cascade: true)
    Category.where(id: top.id).update_all(parent_category_id: leaf.id)

    expect(guardian.category_acl_moderation_ids).to eq([])
  end

  it "fails closed on a missing parent" do
    grant(middle)
    Category.where(id: top.id).update_all(parent_category_id: Category.maximum(:id) + 100)
    readable(top)

    expect(guardian.category_acl_moderation_ids).to eq([])
  end

  it "keeps ordinary group access under an unreadable parent" do
    readable(leaf)

    expect(guardian.secure_category_ids).to include(leaf.id)
    expect(guardian.can_see_category?(leaf)).to eq(true)
  end

  it "does not allow posting" do
    grant(top, cascade: true)

    expect(guardian.can_create_topic_on_category?(top)).to eq(false)
    expect(Category.post_create_allowed(guardian).ids).not_to include(top.id, leaf.id)
  end

  it "does not expose private messages" do
    grant(top, cascade: true)
    pm = Fabricate(:private_message_topic)

    expect(guardian.can_see?(pm)).to eq(false)
  end

  it "does nothing while the feature is off" do
    grant(top, cascade: true)
    SiteSetting.enable_category_moderation_acl = false

    expect(guardian.category_acl_moderation_ids).to eq([])
    expect(guardian.secure_category_ids).not_to include(top.id)
  end

  it "makes no queries for anonymous users or when the feature is off" do
    grant(top, cascade: true)

    anonymous_queries = track_sql_queries { Guardian.new.secure_category_ids }
    expect(anonymous_queries.grep(/access_control_lists/)).to be_empty

    SiteSetting.enable_category_moderation_acl = false
    off_queries = track_sql_queries { guardian.secure_category_ids }
    expect(off_queries.grep(/access_control_lists/)).to be_empty
  end

  it "uses a constant number of queries regardless of category count" do
    grant(top, cascade: true)
    baseline = track_sql_queries { guardian.secure_category_ids }.size

    3.times { Fabricate(:private_category, group: hidden_group, parent_category: top) }
    expect(track_sql_queries { guardian.secure_category_ids }.size).to eq(baseline)
  end

  it "loads only granted categories and their ancestors" do
    grant(leaf)
    unrelated = Fabricate(:private_category, group: hidden_group)
    unrelated_child = Fabricate(:private_category, group: hidden_group, parent_category: unrelated)

    loaded = nil
    allow(DB).to receive(:query_array).and_wrap_original do |original, *args, **kwargs|
      original
        .call(*args, **kwargs)
        .tap do |rows|
          loaded = rows.map(&:first) if loaded.nil? && args.first.include?("RECURSIVE")
        end
    end
    guardian.secure_category_ids

    expect(loaded).to contain_exactly(leaf.id, middle.id, top.id)
    expect(loaded).not_to include(sibling.id, unrelated.id, unrelated_child.id)
  end

  it "keeps Category.secured in line with the guardian" do
    grant(top, cascade: true)
    g = guardian

    expect(Category.secured(g).ids).to include(top.id, middle.id, leaf.id, sibling.id)
    expect(Category.secured(g).ids).to match_array(
      Category.all.select { |category| g.can_see_category?(category) }.map(&:id),
    )
  end

  it "lists reviewables from inherited categories" do
    grant(top, cascade: true)
    reviewable = reviewable_in(leaf)

    expect(Reviewable.list_for(member, status: :pending)).to include(reviewable)
    expect(Reviewable.list_for(Fabricate(:user), status: :pending)).not_to include(reviewable)
  end

  it "does not list reviewables under an unreachable parent" do
    grant(middle)
    reviewable = reviewable_in(middle)

    expect(Reviewable.list_for(member, status: :pending)).not_to include(reviewable)
  end
end
