# frozen_string_literal: true

RSpec.describe Categories::DelegatedGroupPermissions do
  fab!(:user)
  fab!(:parent, :category)
  fab!(:visible_group) { Fabricate(:group, visibility_level: Group.visibility_levels[:public]) }
  fab!(:hidden_group) { Fabricate(:group, visibility_level: Group.visibility_levels[:owners]) }

  let(:rules) { described_class.new(user.guardian) }

  def grant_parent(*group_ids)
    parent.update!(read_restricted: true)
    group_ids.each do |id|
      Fabricate(
        :category_group,
        category: parent,
        group: Group.find(id),
        permission_type: CategoryGroup.permission_types[:readonly],
      )
    end
  end

  it "offers nothing for a public parent" do
    expect(rules.selectable_child_groups(parent)).to eq([])
    expect(rules.for_child(parent, visible_group.id)).to be_nil
  end

  it "offers only visible groups the restricted parent grants, never privacy-breaking ones" do
    grant_parent(
      visible_group.id,
      hidden_group.id,
      Group::AUTO_GROUPS[:trust_level_0],
      Group::AUTO_GROUPS[:logged_in_users],
      Group::AUTO_GROUPS[:everyone],
    )

    expect(rules.selectable_child_groups(parent)).to eq([visible_group])
    expect(rules.for_child(parent, visible_group.id)).to eq(
      visible_group.id => CategoryGroup.permission_types[:readonly],
    )
    expect(rules.for_child(parent, hidden_group.id)).to be_nil
    expect(rules.for_child(parent, Group::AUTO_GROUPS[:everyone])).to be_nil
    expect(rules.for_child(parent, Group::AUTO_GROUPS[:logged_in_users])).to be_nil
    expect(rules.for_child(parent, Group::AUTO_GROUPS[:trust_level_0])).to be_nil
  end

  it "does not offer a visible group the parent does not grant" do
    grant_parent(Group::AUTO_GROUPS[:staff])

    expect(rules.for_child(parent, visible_group.id)).to be_nil
  end
end
