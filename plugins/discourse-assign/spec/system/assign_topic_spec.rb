# frozen_string_literal: true

describe "Assign | Assigning topics" do
  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:assign_modal) { PageObjects::Modals::Assign.new }

  fab!(:admin1, :admin)
  fab!(:admin2, :admin)
  fab!(:searchable_admin, :admin)
  fab!(:keyboard_admin, :admin)
  fab!(:topic)
  fab!(:post) { Fabricate(:post, topic: topic) }

  fab!(:previous_assignment) do
    Fabricate(:topic_assignment, assigned_to: admin2, assigned_by_user: admin1, active: false)
  end

  before do
    SiteSetting.assign_enabled = true
    SiteSetting.prioritize_full_name_in_ux = false
    SiteSetting.whispers_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"
    SiteSetting.assign_allowed_on_groups = "#{Group::AUTO_GROUPS[:staff]}"

    sign_in(admin1)
  end

  describe "with open topic" do
    it "assigns and unassigns using suggested assignees, textarea shortcuts, and keyboard navigation" do
      visit "/t/#{topic.id}"

      topic_page.click_assign_topic
      assign_modal.select_suggested_assignee(admin2)
      assign_modal.confirm

      expect(assign_modal).to be_closed

      expect(topic_page).to have_assigned(user: admin2, at_post: 2)
      expect(find("#topic .assigned-to")).to have_content(admin2.username)

      topic_page.click_unassign_topic

      expect(topic_page).to have_unassigned(user: admin2, at_post: 3)
      expect(page).to have_no_css("#topic .assigned-to")

      shortcut_topic = Fabricate(:topic)
      Fabricate(:post, topic: shortcut_topic)

      visit "/t/#{shortcut_topic.id}"

      topic_page.click_assign_topic
      assign_modal.search_for_assignee(searchable_admin)

      find("body").send_keys(:tab)
      find("body").send_keys(:control, :enter)

      expect(assign_modal).to be_closed

      expect(topic_page).to have_assigned(user: searchable_admin, at_post: 2)
      expect(find("#topic .assigned-to")).to have_content(searchable_admin.username)

      keyboard_topic = Fabricate(:topic)
      Fabricate(:post, topic: keyboard_topic)

      visit "/t/#{keyboard_topic.id}"

      topic_page.click_assign_topic
      assign_modal.select_assignee_with_keyboard(keyboard_admin)
      assign_modal.confirm

      expect(assign_modal).to be_closed

      expect(topic_page).to have_assigned(user: keyboard_admin, at_post: 2)
      expect(find("#topic .assigned-to")).to have_content(keyboard_admin.username)
    end

    it "marks private assigns and shows full name or username fallback when prioritize_full_name_in_ux is enabled" do
      SiteSetting.assigns_public = false

      visit "/t/#{topic.id}"

      topic_page.click_assign_topic
      assign_modal.select_suggested_assignee(admin2)
      assign_modal.confirm

      expect(assign_modal).to be_closed
      expect(topic_page).to have_assigned(
        user: admin2,
        at_post: 2,
        class_attribute: ".private-assign",
      )

      SiteSetting.prioritize_full_name_in_ux = true
      named_topic = Fabricate(:topic)
      Fabricate(:post, topic: named_topic)

      visit "/t/#{named_topic.id}"

      topic_page.click_assign_topic
      assign_modal.select_suggested_assignee(admin2)
      assign_modal.confirm
      expect(find("#topic .assigned-to")).to have_content(admin2.name)

      nameless_topic = Fabricate(:topic)
      Fabricate(:post, topic: nameless_topic)
      admin2.update!(name: nil)

      visit "/t/#{nameless_topic.id}"

      topic_page.click_assign_topic
      assign_modal.select_suggested_assignee(admin2)
      assign_modal.confirm
      expect(find("#topic .assigned-to")).to have_content(admin2.username)
    end

    context "when unassign_on_close is set to true" do
      before { SiteSetting.unassign_on_close = true }

      it "unassigns on close, lets staff assign the previous assignee, and reassigns on open" do
        visit "/t/#{topic.id}"

        topic_page.click_assign_topic
        assign_modal.select_suggested_assignee(admin2)
        assign_modal.confirm

        expect(assign_modal).to be_closed
        expect(topic_page).to have_assigned(user: admin2, at_post: 2)

        find(".timeline-controls .toggle-admin-menu").click
        find(".topic-admin-close").click

        expect(find("#post_3")).to have_content(
          I18n.t("js.action_codes.closed.enabled", when: "just now"),
        )
        expect(page).to have_no_css("#post_4")
        expect(page).to have_no_css("#topic .assigned-to")

        topic_page.click_assign_topic
        assign_modal.select_suggested_assignee(admin2)
        assign_modal.confirm

        expect(find("#topic .assigned-to")).to have_content(admin2.username)
        expect(page).to have_no_css("#post_4")

        SiteSetting.reassign_on_open = true
        reopen_topic = Fabricate(:topic)
        Fabricate(:post, topic: reopen_topic)

        visit "/t/#{reopen_topic.id}"

        topic_page.click_assign_topic
        assign_modal.select_suggested_assignee(admin2)
        assign_modal.confirm

        expect(assign_modal).to be_closed
        expect(topic_page).to have_assigned(user: admin2)

        find(".timeline-controls .toggle-admin-menu").click
        find(".topic-admin-close").click

        expect(find("#post_3")).to have_content(
          I18n.t("js.action_codes.closed.enabled", when: "just now"),
        )
        expect(page).to have_no_css("#post_4")
        expect(page).to have_no_css("#topic .assigned-to")

        find(".timeline-controls .toggle-admin-menu").click
        find(".topic-admin-open").click

        expect(find("#post_4")).to have_content(
          I18n.t("js.action_codes.closed.disabled", when: "just now"),
        )
        expect(page).to have_no_css("#post_5")
        expect(find("#topic .assigned-to")).to have_content(admin2.username)
      end
    end
  end
end
