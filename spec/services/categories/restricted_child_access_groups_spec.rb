# frozen_string_literal: true

RSpec.describe Categories::RestrictedChildAccessGroups do
  fab!(:user)
  fab!(:parent, :category)
  fab!(:visible_group) { Fabricate(:group, visibility_level: Group.visibility_levels[:public]) }
  fab!(:hidden_group) { Fabricate(:group, visibility_level: Group.visibility_levels[:owners]) }

  let(:guardian) { Guardian.new(user) }

  def grant_parent(*group_ids)
    parent.update!(read_restricted: true)
    group_ids.each do |id|
      CategoryGroup.create!(
        category: parent,
        group_id: id,
        permission_type: CategoryGroup.permission_types[:full],
      )
    end
  end

  it "offers nothing for a public parent" do
    expect(described_class.for(guardian, parent)).to eq([])
    expect(described_class.selectable?(guardian, parent, visible_group.id)).to eq(false)
  end

  it "offers only visible groups the restricted parent grants, never privacy-breaking ones" do
    grant_parent(
      visible_group.id,
      hidden_group.id,
      Group::AUTO_GROUPS[:trust_level_0],
      Group::AUTO_GROUPS[:everyone],
    )

    expect(described_class.for(guardian, parent)).to eq([visible_group])
    expect(described_class.selectable?(guardian, parent, visible_group.id)).to eq(true)
    expect(described_class.selectable?(guardian, parent, hidden_group.id)).to eq(false)
    expect(described_class.selectable?(guardian, parent, Group::AUTO_GROUPS[:everyone])).to eq(
      false,
    )
  end

  it "does not offer a visible group the parent does not grant" do
    grant_parent(Group::AUTO_GROUPS[:staff])

    expect(described_class.selectable?(guardian, parent, visible_group.id)).to eq(false)
  end
end
