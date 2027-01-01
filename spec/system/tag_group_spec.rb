# frozen_string_literal: true

describe "Tag Groups" do
  with_select_controls(false)

  fab!(:admin)
  fab!(:tag1) { Fabricate(:tag, name: "cats") }
  fab!(:tag2) { Fabricate(:tag, name: "bats") }
  fab!(:tag3) { Fabricate(:tag, name: "rats") }
  fab!(:parent_tag) { Fabricate(:tag, name: "parent-tag") }

  let(:tag_groups_page) { PageObjects::Pages::AdminTagGroups.new }

  before do
    SiteSetting.tagging_enabled = true
    sign_in(admin)
  end

  # parity: tag-groups.show
  # parity: tag-groups.sidebar-navigation
  it "can view, navigate, create, edit, and delete tag groups" do
    tag_group =
      Fabricate(:tag_group, name: "Ats", tags: [tag1, tag2]).tap do |tg|
        tg.update!(parent_tag: parent_tag)
        tg.permissions = { 0 => TagGroupPermission.permission_types[:readonly] }
        tg.save!
      end
    Fabricate(:tag_group, name: "Group One", tags: [tag1])
    Fabricate(:tag_group, name: "Group Two", tags: [tag2, tag3])
    Fabricate(:tag_group, name: "Animals", tags: [tag1, tag2])
    Fabricate(:tag_group, name: "To Delete", tags: [tag1])

    tag_groups_page.visit_tag_group(tag_group)

    expect(tag_groups_page).to have_tags_label
    expect(tag_groups_page).to have_parent_tag_label
    expect(tag_groups_page).to have_visible_permission_label
    expect(tag_groups_page).to have_tag_group_in_sidebar("Ats")
    expect(tag_groups_page).to have_tag_in_group("cats")
    expect(tag_groups_page).to have_tag_in_group("bats")

    tag_groups_page.click_tag_group("Group One")
    expect(tag_groups_page).to have_name("Group One")
    expect(tag_groups_page).to have_tag_in_group("cats")
    expect(tag_groups_page).to have_no_tag_in_group("bats")

    tag_groups_page.click_tag_group("Group Two")
    expect(tag_groups_page).to have_name("Group Two")
    expect(tag_groups_page).to have_tag_in_group("bats")
    expect(tag_groups_page).to have_tag_in_group("rats")
    expect(tag_groups_page).to have_no_tag_in_group("cats")

    tag_groups_page.visit
    expect(tag_groups_page).to have_tag_group_in_sidebar("Ats")

    tag_groups_page.click_new_tag_group
    tag_groups_page.fill_name("New Test Group")

    tag_groups_page.tags_chooser.expand
    tag_groups_page.tags_chooser.search("cats")
    tag_groups_page.tags_chooser.select_row_by_name("cats")
    tag_groups_page.tags_chooser.search("new-tag-one")
    tag_groups_page.tags_chooser.select_row_by_value("new-tag-one")
    tag_groups_page.tags_chooser.search("new-tag-two")
    tag_groups_page.tags_chooser.select_row_by_value("new-tag-two")
    tag_groups_page.tags_chooser.collapse

    tag_groups_page.parent_tag_chooser.expand
    tag_groups_page.parent_tag_chooser.search("parent-tag")
    tag_groups_page.parent_tag_chooser.select_row_by_name("parent-tag")

    tag_groups_page.select_visible_permission
    tag_groups_page.save

    expect(tag_groups_page).to have_tag_group_in_sidebar("New Test Group")

    page.refresh

    expect(tag_groups_page).to have_tag_group_in_sidebar("New Test Group")

    tag_groups_page.click_tag_group("New Test Group")
    expect(tag_groups_page).to have_tag_in_group("cats")
    expect(tag_groups_page).to have_tag_in_group("new-tag-one")
    expect(tag_groups_page).to have_tag_in_group("new-tag-two")
    expect(page).to have_css(".parent-tag-section .tag-chooser", text: "parent-tag")
    expect(tag_groups_page).to have_visible_permission_checked

    tag_groups_page.click_tag_group("Animals")
    expect(tag_groups_page).to have_tag_in_group("cats")
    expect(tag_groups_page).to have_tag_in_group("bats")

    tag_groups_page.tags_chooser.expand
    tag_groups_page.tags_chooser.unselect_by_name("bats")
    tag_groups_page.tags_chooser.search("rats")
    tag_groups_page.tags_chooser.select_row_by_name("rats")
    tag_groups_page.tags_chooser.search("new-animal-one")
    tag_groups_page.tags_chooser.select_row_by_value("new-animal-one")
    tag_groups_page.tags_chooser.search("new-animal-two")
    tag_groups_page.tags_chooser.select_row_by_value("new-animal-two")
    tag_groups_page.tags_chooser.collapse

    tag_groups_page.select_visible_permission
    tag_groups_page.save

    page.refresh
    tag_groups_page.click_tag_group("Animals")

    expect(tag_groups_page).to have_tag_in_group("cats")
    expect(tag_groups_page).to have_tag_in_group("rats")
    expect(tag_groups_page).to have_no_tag_in_group("bats")
    expect(tag_groups_page).to have_tag_in_group("new-animal-one")
    expect(tag_groups_page).to have_tag_in_group("new-animal-two")
    expect(tag_groups_page).to have_visible_permission_checked

    expect(tag_groups_page).to have_tag_group_in_sidebar("To Delete")
    tag_groups_page.click_tag_group("To Delete")
    expect(tag_groups_page).to have_name("To Delete")
    tag_groups_page.click_delete.click_yes

    expect(tag_groups_page).to have_no_tag_group_in_sidebar("To Delete")
  end

  describe "editing a private tag group's permissions are preserved" do
    fab!(:staff_group, :group)
    fab!(:private_tag_group) do
      Fabricate(:tag_group, name: "Private Group", tags: [tag1, tag2]).tap do |tg|
        tg.permissions = { staff_group.id => TagGroupPermission.permission_types[:full] }
        tg.save!
      end
    end

    # parity: tag-groups.permissions.private-preserved
    it "preserves permissions when navigating from a public group, re-selecting groups, and blocking empty group save" do
      public_tag_group = Fabricate(:tag_group, name: "Public Group", tags: [tag1])

      tag_groups_page.visit_tag_group(public_tag_group)
      expect(tag_groups_page).to have_public_permission_checked

      tag_groups_page.click_tag_group("Private Group")
      expect(tag_groups_page).to have_private_permission_checked

      tag_groups_page.tags_chooser.expand
      tag_groups_page.tags_chooser.search("rats")
      tag_groups_page.tags_chooser.select_row_by_name("rats")
      tag_groups_page.tags_chooser.collapse

      tag_groups_page.save

      page.refresh
      tag_groups_page.click_tag_group("Private Group")

      expect(tag_groups_page).to have_tag_in_group("rats")
      expect(tag_groups_page).to have_private_permission_checked
      expect(tag_groups_page).to have_private_group(staff_group.name)

      tag_groups_page.private_group_chooser.expand
      tag_groups_page.private_group_chooser.unselect_by_name(staff_group.name)
      tag_groups_page.private_group_chooser.select_row_by_name(staff_group.name)
      tag_groups_page.private_group_chooser.collapse

      tag_groups_page.tags_chooser.expand
      tag_groups_page.tags_chooser.unselect_by_name("bats")
      tag_groups_page.tags_chooser.collapse

      tag_groups_page.save

      page.refresh
      tag_groups_page.click_tag_group("Private Group")

      expect(tag_groups_page).to have_tag_in_group("rats")
      expect(tag_groups_page).to have_no_tag_in_group("bats")
      expect(tag_groups_page).to have_private_permission_checked
      expect(tag_groups_page).to have_private_group(staff_group.name)

      tag_groups_page.private_group_chooser.expand
      tag_groups_page.private_group_chooser.unselect_by_name(staff_group.name)
      tag_groups_page.private_group_chooser.collapse

      tag_groups_page.save

      dialog = PageObjects::Components::Dialog.new
      expect(dialog).to have_content(I18n.t("js.tagging.groups.cannot_save.no_groups"))
      dialog.click_yes

      page.refresh
      tag_groups_page.click_tag_group("Private Group")

      expect(tag_groups_page).to have_private_permission_checked
      expect(tag_groups_page).to have_private_group(staff_group.name)
    end
  end

  context "with the new select controls" do
    with_select_controls(true)

    # parity: tag-groups.create
    # parity: tag-groups.edit
    it "shows, creates and edits tag groups with existing and brand-new tags" do
      ats = Fabricate(:tag_group, name: "Ats", tags: [tag1, tag2], parent_tag: parent_tag)
      tag_group = Fabricate(:tag_group, name: "Animals", tags: [tag1, tag2])

      tag_groups_page.visit_tag_group(ats)

      expect(tag_groups_page.tags_chooser).to have_chip_names("bats", "cats")
      expect(tag_groups_page.parent_tag_chooser).to have_name("parent-tag")
      expect(tag_groups_page.parent_tag_chooser).to have_no_chip_name("parent-tag")

      tag_groups_page.visit
      tag_groups_page.click_new_tag_group
      tag_groups_page.fill_name("New Test Group")

      tags_chooser = tag_groups_page.tags_chooser
      tags_chooser.open
      tags_chooser.search("cats")
      tags_chooser.select_by_name("cats")
      tags_chooser.search("new-tag-one")
      tags_chooser.select("tag-name:new-tag-one")
      tags_chooser.search("new-tag-two")
      tags_chooser.select("tag-name:new-tag-two")
      tags_chooser.close

      parent_tag_chooser = tag_groups_page.parent_tag_chooser
      parent_tag_chooser.open
      parent_tag_chooser.search("parent-tag")
      parent_tag_chooser.select_by_name("parent-tag")
      parent_tag_chooser.close

      tag_groups_page.select_visible_permission
      tag_groups_page.save

      expect(tag_groups_page).to have_tag_group_in_sidebar("New Test Group")

      page.refresh
      tag_groups_page.click_tag_group("New Test Group")

      expect(tag_groups_page).to have_tag_in_group("cats")
      expect(tag_groups_page).to have_tag_in_group("new-tag-one")
      expect(tag_groups_page).to have_tag_in_group("new-tag-two")
      expect(page).to have_css(".parent-tag-section .d-select-tag", text: "parent-tag")
      expect(tag_groups_page).to have_visible_permission_checked

      created = TagGroup.find_by(name: "New Test Group")
      expect(created.tags.pluck(:name)).to contain_exactly("cats", "new-tag-one", "new-tag-two")
      expect(created.parent_tag).to eq(parent_tag)

      tag_groups_page.visit
      tag_groups_page.click_tag_group("Animals")

      expect(tag_groups_page).to have_tag_in_group("cats")
      expect(tag_groups_page).to have_tag_in_group("bats")

      tags_chooser = tag_groups_page.tags_chooser
      tags_chooser.remove_by_name("bats")
      expect(tag_groups_page).to have_no_tag_in_group("bats")
      tags_chooser.open
      tags_chooser.search("rats")
      tags_chooser.select_by_name("rats")
      tags_chooser.search("new-animal-one")
      tags_chooser.select("tag-name:new-animal-one")
      tags_chooser.close

      tag_groups_page.select_visible_permission
      tag_groups_page.save

      page.refresh
      tag_groups_page.click_tag_group("Animals")

      expect(tag_groups_page).to have_tag_in_group("cats")
      expect(tag_groups_page).to have_tag_in_group("rats")
      expect(tag_groups_page).to have_tag_in_group("new-animal-one")
      expect(tag_groups_page).to have_no_tag_in_group("bats")
      expect(tag_group.reload.tags.pluck(:name)).to contain_exactly(
        "cats",
        "rats",
        "new-animal-one",
      )
    end
  end
end
