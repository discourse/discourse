# frozen_string_literal: true

describe "Admin Users Page" do
  fab!(:current_user, :admin)
  fab!(:group_1) { Fabricate(:group, name: "group_a") }
  fab!(:group_2) { Fabricate(:group, name: "group_b") }
  fab!(:group_3) { Fabricate(:group, name: "group_c") }

  let(:admin_groups_page) { PageObjects::Pages::AdminGroups.new }

  before { sign_in(current_user) }

  it "shows list of active users and allows to filter" do
    admin_groups_page.visit

    # Sorted by name like the server does, as the automatic groups' names depend on the locale.
    visible_groups =
      Group.where(
        id: [
          *Group::AUTO_GROUPS.values_at(
            :admins,
            :moderators,
            :staff,
            :trust_level_0,
            :trust_level_1,
            :trust_level_2,
            :trust_level_3,
            :trust_level_4,
          ),
          group_1.id,
          group_2.id,
          group_3.id,
        ],
      ).order(:name)
    expect(admin_groups_page).to have_groups(
      visible_groups.map { |group| group.full_name.presence || group.name },
    )

    admin_groups_page.search("group")
    expect(admin_groups_page).to have_groups(%w[group_a group_b group_c])

    admin_groups_page.search("group_c")
    expect(admin_groups_page).to have_groups(%w[group_c])
  end
end
