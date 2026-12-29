# frozen_string_literal: true

describe "Group" do
  let(:group_page) { PageObjects::Pages::Group.new }
  let(:group_index_page) { PageObjects::Pages::GroupIndex.new }
  let(:group_form_page) { PageObjects::Pages::GroupForm.new }
  let(:dialog) { PageObjects::Components::Dialog.new }

  fab!(:admin)
  fab!(:group)

  before { sign_in(admin) }

  it "creates groups with and without matching email domains, updates flair, and deletes a group" do
    group_index_page.visit

    screenshot_marker(label: "groups")

    group_index_page.click_new_group

    group_form_page.fill_in("name", with: "illuminati")
    group_form_page.fill_in("full_name", with: "The Illuminati")

    expect(group_form_page).to have_css(".tip.good")

    group_form_page.add_automatic_email_domain("illumi.net")
    group_form_page.click_save

    expect(page).to have_current_path("/g/illuminati")

    Fabricate(:user, email: "ted@second-illumi.net")

    group_index_page.visit
    group_index_page.click_new_group

    group_form_page.fill_in("name", with: "second_illuminati")
    group_form_page.fill_in("full_name", with: "The Second Illuminati")

    expect(group_form_page).to have_css(".tip.good")

    group_form_page.add_automatic_email_domain("second-illumi.net")

    group_form_page.click_save
    expect(dialog).to be_open
    expect(dialog).to have_content(
      I18n.t("admin_js.admin.groups.manage.membership.automatic_membership_user_count", count: 1),
    )

    dialog.click_no
    expect(page).to have_current_path("/g/custom/new")

    group_form_page.click_save
    expect(dialog).to be_open

    dialog.click_yes
    expect(page).to have_current_path("/g/second_illuminati")

    group.update_columns(flair_bg_color: "12345 ", flair_color: "12345 ")
    group_page.visit(group)

    group_page.click_manage
    group_page.click_membership

    group_page.fill_in("title", with: "The Illuminati")
    group_page.click_save
    expect(group_page).to have_saved

    group_page.visit(group)
    group_page.click_manage
    group_page.click_membership
    expect(page).to have_field("flair_bg_color", with: "12345 ")
    page.find("#avatar-flair-icon").click
    expect(page).to have_field("flair_color", with: "12345 ")

    flair_group = Fabricate(:group, flair_icon: "bars")
    group_page.visit(flair_group)
    expect(group_page).to have_css(".group-avatar-flair svg.d-icon-bars")

    group_page.click_manage
    group_page.click_membership
    icon_picker = PageObjects::Components::DIconGridPicker.new(".group-flair-inputs")
    icon_picker.expand.select_icon("heart")
    group_page.fill_in("flair_bg_color", with: "#abc")
    group_page.click_save

    expect(group_page).to have_saved
    expect(group_page).to have_css(".group-avatar-flair svg.d-icon-heart")
    expect(group_page).to have_css(
      '.group-avatar-flair .avatar-flair[style*="background-color: #abc"]',
    )

    group_page.visit(group)
    group_page.delete_group
    expect(page).to have_current_path("/g")
  end

  describe "update default notification level" do
    let(:default_notifications_modal) { PageObjects::Modals::GroupDefaultNotifications.new }

    fab!(:user1, :user)
    fab!(:user2, :user)

    before do
      group.update!(default_notification_level: NotificationLevels.all[:regular])
      group.add(user1)
      group.add(user2)
    end

    it "prompts when changing notification level affects existing users and honors Yes and No" do
      group_page.visit(group)
      group_page.click_manage
      group_page.click_interaction
      group_page.select_default_notification_level(NotificationLevels.all[:tracking])
      group_page.click_save

      expect(default_notifications_modal).to be_open
      expect(default_notifications_modal).to have_content(
        I18n.t("js.groups.default_notifications.modal_description", count: 2),
      )

      default_notifications_modal.click_yes
      expect(group_page).to have_saved
      expect(user1.group_users.find_by(group: group).reload.notification_level).to eq(
        NotificationLevels.all[:tracking],
      )
      expect(user2.group_users.find_by(group: group).reload.notification_level).to eq(
        NotificationLevels.all[:tracking],
      )

      group_page.visit(group)
      group_page.click_manage
      group_page.click_interaction
      group_page.select_default_notification_level(NotificationLevels.all[:watching])
      group_page.click_save

      expect(default_notifications_modal).to be_open
      default_notifications_modal.click_no
      expect(group_page).to have_saved

      expect(group.reload.default_notification_level).to eq(NotificationLevels.all[:watching])
      expect(user1.group_users.find_by(group: group).reload.notification_level).to eq(
        NotificationLevels.all[:tracking],
      )
      expect(user2.group_users.find_by(group: group).reload.notification_level).to eq(
        NotificationLevels.all[:tracking],
      )
    end
  end
end
