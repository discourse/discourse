# frozen_string_literal: true

describe "Admin Users Page" do
  fab!(:current_user, :admin)
  fab!(:group_1) { Fabricate(:group, name: "group_a") }
  fab!(:group_2) { Fabricate(:group, name: "group_b") }
  fab!(:group_3) { Fabricate(:group, name: "group_c") }

  let(:admin_groups_page) { PageObjects::Pages::AdminGroups.new }

  before { sign_in(current_user) }

  # parity: groups.list
  # parity: groups.list.filter
  it "shows list of active users and allows to filter" do
    admin_groups_page.visit

    expect(admin_groups_page).to have_groups(
      [
        "Admins",
        "group_a",
        "group_b",
        "group_c",
        "Moderators",
        "Staff",
        "Trust level 0",
        "Trust level 1",
        "Trust level 2",
        "Trust level 3",
        "Trust level 4",
      ],
    )

    admin_groups_page.search("group")
    expect(admin_groups_page).to have_groups(%w[group_a group_b group_c])

    admin_groups_page.search("group_c")
    expect(admin_groups_page).to have_groups(%w[group_c])
  end

  describe "in the Groups › All groups tab" do
    before { SiteSetting.admin_new_navigation = true }

    it "lists the groups, filters by a group's type from its badge and searches" do
      admin_groups_page.visit

      expect(page).to have_current_path("/admin/features/members/groups/all-groups")
      expect(admin_groups_page).to have_listed_groups(%w[group_a group_b group_c], count: 11)

      admin_groups_page.filter_by_badge("group_a")
      expect(admin_groups_page).to have_listed_groups(%w[group_a group_b group_c])
      expect(page).to have_current_path(/type=close/)

      admin_groups_page.search_list("group_c")
      expect(admin_groups_page).to have_listed_groups(%w[group_c])
      expect(page).to have_current_path(/filter=group_c/)
    end
  end
end
