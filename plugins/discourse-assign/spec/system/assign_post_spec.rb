# frozen_string_literal: true

describe "Assign | Assigning posts" do
  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:assign_modal) { PageObjects::Modals::Assign.new }

  fab!(:staff_user) { Fabricate(:user, groups: [Group[:staff]]) }
  fab!(:searchable_staff_user) { Fabricate(:user, groups: [Group[:staff]]) }
  fab!(:admin)
  fab!(:topic)
  fab!(:post1) { Fabricate(:post, topic: topic) }
  fab!(:post2) { Fabricate(:post, topic: topic) }

  fab!(:previous_assignment) do
    Fabricate(:topic_assignment, assigned_to: staff_user, assigned_by_user: admin, active: false)
  end

  before do
    SiteSetting.assign_enabled = true
    SiteSetting.whispers_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"
    SiteSetting.prioritize_full_name_in_ux = false

    admin.update!(last_seen_at: 1.day.ago)
    sign_in(admin)
  end

  def assign_post(post, assignee)
    topic_page.click_assign_post(post)
    assign_modal.select_suggested_assignee(assignee)
    assign_modal.confirm
  end

  describe "with open topic" do
    it "can assign with shortcuts, reload, and unassign" do
      visit "/t/#{topic.id}"

      topic_page.click_assign_post(post2)
      assign_modal.search_for_assignee(searchable_staff_user)

      find("body").send_keys(:tab)
      find("body").send_keys(:control, :enter)

      expect(assign_modal).to be_closed
      expect(topic_page).to have_assigned_post(user: searchable_staff_user, at_post: 3)
      expect(topic_page).to have_post_assignment(post1, searchable_staff_user.username)
      expect(topic_page).to have_post_assignment(post2, searchable_staff_user.username)

      # Use short polling after the reload. An update published between the backlog
      # snapshot and live registration otherwise waits for the long poll to expire.
      page.driver.with_browser_page { |browser_page| browser_page.add_init_script(script: <<~JS) }
          Object.defineProperty(window, "MessageBus", {
            configurable: true,
            set(bus) {
              delete window.MessageBus;
              window.MessageBus = bus;
              bus.enableLongPolling = false;
            },
          });
        JS
      visit "/t/#{topic.id}"

      expect(topic_page).to have_post_assignment(post2, searchable_staff_user.username)
      topic_page.click_unassign_post(post2)

      expect(topic_page).to have_unassigned_from_post(user: searchable_staff_user, at_post: 4)
      expect(page).to have_no_css("#topic .assigned-to")
    end

    it "marks private assigns and shows full name or username fallback when prioritize_full_name_in_ux is enabled" do
      SiteSetting.assigns_public = false

      visit "/t/#{topic.id}"

      assign_post(post2, staff_user)

      expect(assign_modal).to be_closed
      expect(topic_page).to have_assigned_post(
        user: staff_user,
        at_post: 3,
        class_attribute: ".private-assign",
      )
      expect(topic_page).to have_post_assignment(post1, staff_user.username)
      expect(topic_page).to have_post_assignment(post2, staff_user.username)

      SiteSetting.assigns_public = true
      SiteSetting.prioritize_full_name_in_ux = true
      named_topic = Fabricate(:topic)
      named_post1 = Fabricate(:post, topic: named_topic)
      named_post2 = Fabricate(:post, topic: named_topic)

      visit "/t/#{named_topic.id}"

      assign_post(named_post2, staff_user)

      expect(topic_page).to have_post_assignment(named_post1, staff_user.name)
      expect(topic_page).to have_post_assignment(named_post2, staff_user.name)

      nameless_topic = Fabricate(:topic)
      nameless_post1 = Fabricate(:post, topic: nameless_topic)
      nameless_post2 = Fabricate(:post, topic: nameless_topic)
      staff_user.update!(name: nil)

      visit "/t/#{nameless_topic.id}"

      assign_post(nameless_post2, staff_user)

      expect(topic_page).to have_post_assignment(nameless_post1, staff_user.username)
      expect(topic_page).to have_post_assignment(nameless_post2, staff_user.username)
    end

    context "when unassign_on_close is set to true" do
      before { SiteSetting.unassign_on_close = true }

      it "unassigns on close, lets staff reassign the previous assignee, and reassigns on open" do
        visit "/t/#{topic.id}"

        assign_post(post2, staff_user)

        expect(assign_modal).to be_closed
        expect(topic_page).to have_assigned_post(user: staff_user, at_post: 3)

        find(".timeline-controls .toggle-admin-menu").click
        find(".topic-admin-close").click

        expect(find("#post_4")).to have_content(
          I18n.t("js.action_codes.closed.enabled", when: "just now"),
        )
        expect(page).to have_no_css("#post_5")
        expect(page).to have_no_css("#topic .assigned-to")

        assign_post(post2, staff_user)

        expect(topic_page).to have_post_assignment(post1, staff_user.username)
        expect(topic_page).to have_post_assignment(post2, staff_user.username)
        expect(page).to have_no_css("#post_5")

        SiteSetting.reassign_on_open = true
        reopen_topic = Fabricate(:topic)
        reopen_post1 = Fabricate(:post, topic: reopen_topic)
        reopen_post2 = Fabricate(:post, topic: reopen_topic)

        visit "/t/#{reopen_topic.id}"

        assign_post(reopen_post2, staff_user)
        expect(assign_modal).to be_closed
        expect(topic_page).to have_assigned_post(user: staff_user, at_post: 3)

        find(".timeline-controls .toggle-admin-menu").click
        find(".topic-admin-close").click

        expect(find("#post_4")).to have_content(
          I18n.t("js.action_codes.closed.enabled", when: "just now"),
        )
        expect(page).to have_no_css("#post_5")
        expect(page).to have_no_css("#topic .assigned-to")

        find(".timeline-controls .toggle-admin-menu").click
        find(".topic-admin-open").click

        expect(find("#post_5")).to have_content(
          I18n.t("js.action_codes.closed.disabled", when: "just now"),
        )
        expect(page).to have_no_css("#post_6")
        expect(topic_page).to have_post_assignment(reopen_post1, staff_user.username)
        expect(topic_page).to have_post_assignment(reopen_post2, staff_user.username)
      end
    end
  end
end
