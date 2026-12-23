# frozen_string_literal: true

require_relative "../support/concord_sidebar"

RSpec.describe "Concord sidebar" do
  include_context "with the Concord sidebar"

  describe "privacy" do
    let(:privacy_form) do
      PageObjects::Components::FormKit.new(".concord-channel-privacy-modal form")
    end

    def open_privacy(name)
      link = channel_link(name)
      link.hover
      link.find(".sidebar-section-hover-button").click
      find(".concord-action-menu [data-item-id='privacy']").click
    end

    it "makes a forum channel private, and public again" do
      visit("/latest")

      open_privacy("forum-lounge")
      expect(privacy_form.field("isPrivate")).to have_value(false)
      privacy_form.field("isPrivate").toggle
      group_chooser.expand
      group_chooser.search(group.name)
      group_chooser.select_row_by_name(group.name)
      group_chooser.collapse
      screenshot("privacy")
      submit_modal

      expect(page).to have_no_css(".concord-channel-privacy-modal")
      expect(category.reload.read_restricted).to eq(true)
      expect(category.category_groups.pluck(:group_id)).to contain_exactly(group.id)

      open_privacy("forum-lounge")
      expect(privacy_form.field("isPrivate")).to have_value(true)
      privacy_form.field("isPrivate").toggle
      submit_modal

      expect(page).to have_no_css(".concord-channel-privacy-modal")
      expect(category.reload.read_restricted).to eq(false)
    end

    it "keeps the groups a forum's subcategories use" do
      designers = Fabricate(:group, name: "designers")
      Fabricate(:private_category, group: designers, parent_category: category, name: "Mockups")
      visit("/latest")

      open_privacy("forum-lounge")
      privacy_form.field("isPrivate").toggle
      expect(page).to have_css(".concord-channel-privacy-modal", text: "designers")
      submit_modal

      expect(page).to have_no_css(".concord-channel-privacy-modal")
      expect(category.reload.read_restricted).to eq(true)
      expect(category.category_groups.pluck(:group_id)).to contain_exactly(designers.id)
    end

    it "can't make a forum private while a subcategory is public" do
      Fabricate(:category, parent_category: category, name: "Campfire stories")
      visit("/latest")

      open_privacy("forum-lounge")
      expect(page).to have_css(
        ".form-kit__field[data-name='isPrivate'] button[role='switch'][disabled]",
        visible: :all,
      )
      expect(page).to have_css(".concord-channel-privacy-modal", text: "Campfire stories")
    end

    it "explains what a private parent allows a subcategory" do
      parent = Fabricate(:private_category, group: Group[:staff], name: "Private events")
      design =
        Fabricate(:private_category, group: Group[:staff], parent_category: parent, name: "Design")
      visit("/c/#{parent.slug}/#{design.slug}/#{design.id}")

      open_privacy("forum-#{parent.slug}/#{design.slug}")
      modal = find(".concord-channel-privacy-modal")
      expect(modal).to have_text(
        "Stays private, since its Private events parent category is private.",
      )
      expect(modal).to have_text("Only groups that can see Private events can be added: staff.")
      expect(page).to have_css(
        ".form-kit__field[data-name='isPrivate'] button[role='switch'][disabled]",
        visible: :all,
      )
      screenshot("privacy-private-parent")

      modal.first(".concord-channel-privacy-modal__parent", text: "Private events").click
      expect(page).to have_current_path(%r{/c/#{parent.slug}/edit/security})
      expect(page).to have_no_css(".concord-channel-privacy-modal")
    end

    it "makes a text channel private through the category backing it" do
      container = Fabricate(:category, name: "Chat channels", slug: "chat-channels")
      backing = Fabricate(:category, name: "plans", parent_category: container)
      channel = Fabricate(:category_channel, chatable: backing, name: "plans")
      channel.add(admin)
      visit("/latest")

      open_privacy("text-plans")
      privacy_form.field("isPrivate").toggle
      group_chooser.expand
      group_chooser.search(group.name)
      group_chooser.select_row_by_name(group.name)
      group_chooser.collapse
      submit_modal

      expect(page).to have_no_css(".concord-channel-privacy-modal")
      expect(backing.reload.read_restricted).to eq(true)
      expect(backing.category_groups.pluck(:group_id, :permission_type)).to contain_exactly(
        [group.id, CategoryGroup.permission_types[:create_post]],
      )
      expect(container.reload.read_restricted).to eq(false)
    end

    it "points a chat channel on a shared category at that category" do
      visit("/latest")

      open_privacy("text-hangout")
      expect(page).to have_css(".concord-channel-privacy-modal__shared", text: "Lounge")
      find(".concord-channel-privacy-modal .btn", text: "Open category security").click
      expect(page).to have_current_path(%r{/c/#{category.slug}/edit/security})
    end

    it "makes a voice channel private" do
      visit("/latest")

      open_privacy("live-room-#{voice_room.id}")
      privacy_form.field("isPrivate").toggle
      submit_modal

      expect(page).to have_no_css(".concord-channel-privacy-modal")
      expect(voice_room.reload.public).to eq(false)
    end
  end

  describe "user panel" do
    it "puts the user's status emoji on their avatar" do
      SiteSetting.enable_user_status = true
      admin.set_status!("Out camping", "tent")
      visit("/latest")

      expect(find(".concord-user-panel__subtitle")).to have_text("Out camping")
      avatar, status = page.evaluate_script(<<~JS)
        [".concord-user-panel__avatar .avatar", ".concord-user-panel__avatar .user-status-background"]
          .map((s) => { const r = document.querySelector(s).getBoundingClientRect(); return { right: r.right, bottom: r.bottom }; })
      JS
      expect(status["right"]).to be_within(4).of(avatar["right"])
      expect(status["bottom"]).to be_within(2).of(avatar["bottom"])
      screenshot("user-panel-status")
    end

    it "shows the display name over the username, without saying either twice" do
      admin.update!(name: "Anne Admin")
      visit("/latest")

      panel = find(".concord-user-panel")
      expect(panel).to have_css(".concord-user-panel__name", exact_text: "Anne Admin")
      expect(panel).to have_css(".concord-user-panel__subtitle", exact_text: admin.username)

      admin.update!(name: "")
      visit("/latest")
      panel = find(".concord-user-panel")
      expect(panel).to have_css(".concord-user-panel__name", exact_text: admin.username)
      expect(panel).to have_no_css(".concord-user-panel__subtitle")
    end

    it "opens the notifications menu from the bell" do
      Fabricate(:notification, user: admin)
      visit("/latest")

      panel = find(".concord-user-panel")
      expect(panel).to have_css(
        ".concord-user-panel__name",
        text: admin.name.presence || admin.username,
      )
      expect(panel).to have_css(".concord-user-panel__notifications .badge-notification", text: "1")
      expect(panel).to have_no_css(
        ".concord-user-panel__avatar .badge-notification",
        visible: :visible,
      )
      screenshot("user-panel")

      panel.find(".concord-user-panel__notifications").click
      expect(page).to have_css(".concord-user-menu .user-menu .quick-access-panel")
      tabs_left, panel_left = page.evaluate_script(<<~JS)
        [".concord-user-menu .menu-tabs-container", ".concord-user-menu .quick-access-panel"]
          .map((s) => document.querySelector(s).getBoundingClientRect().left)
      JS
      expect(tabs_left).to be < panel_left
      expect(page).to have_no_css(".concord-user-menu #user-menu-button-profile", visible: :visible)
      screenshot("user-menu")
    end

    it "opens the profile menu from the user's name" do
      visit("/latest")

      find(".concord-user-panel__me").click
      menu = find(".concord-profile-menu #quick-access-profile")
      expect(menu).to have_css("li.preferences")
      expect(menu).to have_css("li.logout")
      expect(page.evaluate_script(<<~JS)).to eq("400")
        getComputedStyle(document.querySelector(".concord-profile-menu li.summary .item-label")).fontWeight
      JS
      screenshot("profile-menu")

      menu.find("li.preferences a").click
      expect(page).to have_current_path(%r{/u/#{admin.username}/preferences})
      expect(page).to have_no_css(".concord-profile-menu")
    end

    it "offers log in and sign up when signed out" do
      Capybara.reset_sessions!
      visit("/latest")

      expect(page).to have_css(".concord-user-panel .concord-user-panel__login")
      expect(page).to have_css(".concord-user-panel .concord-user-panel__signup")
    end

    it "renders sidebar-footer-actions connectors in the user panel" do
      component = Fabricate(:theme, component: true)
      Fabricate(
        :theme_field,
        theme: component,
        type_id: ThemeField.types[:js],
        target_id: Theme.targets[:extra_js],
        name: "discourse/api-initializers/test-sidebar-footer-action.gjs",
        value: <<~GJS,
          import { apiInitializer } from "discourse/lib/api";

          export default apiInitializer((api) => {
            api.renderInOutlet(
              "sidebar-footer-actions",
              <template>
                <button
                  class="btn-flat sidebar-footer-actions-button test-sidebar-footer-action"
                  type="button"
                >
                  Custom action
                </button>
              </template>
            );
          });
        GJS
      )
      theme.add_relative_theme!(:child, component)

      visit("/latest")

      panel = find(".concord-user-panel")
      expect(panel).to have_css(".sidebar-footer-actions .test-sidebar-footer-action")
      expect(page).to have_css(".test-sidebar-footer-action", count: 1, visible: :all)
      expect(page).to have_no_css(".sidebar-footer-wrapper", visible: :all)
      row_bottom, actions_top = page.evaluate_script(<<~JS)
        [
          document.querySelector(".concord-user-panel__row").getBoundingClientRect().bottom,
          document.querySelector(".concord-user-panel .sidebar-footer-actions").getBoundingClientRect().top,
        ]
      JS
      expect(actions_top).to be >= row_bottom

      Capybara.reset_sessions!
      visit("/latest")

      panel = find(".concord-user-panel")
      expect(panel).to have_css(".concord-user-panel__login")
      expect(panel).to have_css(".sidebar-footer-actions .test-sidebar-footer-action")
      expect(page).to have_css(".test-sidebar-footer-action", count: 1, visible: :all)
      expect(page).to have_no_css(".sidebar-footer-wrapper", visible: :all)
      row_bottom, actions_top = page.evaluate_script(<<~JS)
        [
          document.querySelector(".concord-user-panel__row").getBoundingClientRect().bottom,
          document.querySelector(".concord-user-panel .sidebar-footer-actions").getBoundingClientRect().top,
        ]
      JS
      expect(actions_top).to be >= row_bottom
    end

    it "has no member list when signed out" do
      Capybara.reset_sessions!
      visit("/c/#{category.slug}/#{category.id}")

      expect(page).to have_css(".concord-channel-header__name", text: category.name)
      expect(page).to have_no_css(".concord-channel-header [data-action-id='member-list']")
      expect(page).to have_no_css(".concord-member-list")
      expect(page).to have_no_css("body.concord-member-list-open")
    end

    it "leaves the log in and sign up pages to core" do
      Capybara.reset_sessions!

      %w[/login /signup].each do |path|
        visit(path)
        expect(page).to have_css(".d-header .home-logo-wrapper-outlet", visible: :visible)
        expect(page).to have_no_css(".concord-channel-header, .concord-member-list")
        expect(page).to have_no_css("body.concord-member-list-open")
        screenshot("auth#{path.tr("/", "-")}")
      end
    end
  end

  describe "member list" do
    fab!(:member) { Fabricate(:user, username: "camper") }
    fab!(:outsider) { Fabricate(:user, username: "stranger") }

    let(:list) { find(".concord-member-list") }

    before do
      chat_channel.add(member)
      DirectoryItem.refresh!
    end

    def section(id)
      list.find(".concord-member-list__section[data-section-id='#{id}']")
    end

    it "lists a chat channel's members, with online admins under their role" do
      visit("/chat/c/hangout/#{chat_channel.id}")

      expect(section("role-admins")).to have_css("[data-username='#{admin.username}']")
      expect(section("offline")).to have_css("[data-username='camper']")
      expect(list).to have_no_css("[data-username='stranger']")
      screenshot("member-list")
      expect(page.evaluate_script(<<~JS)).to eq("0px")
        getComputedStyle(document.querySelector(".full-page-chat")).borderRightWidth
      JS
    end

    it "lists everyone online in a public channel, but only members in a private one" do
      PresenceChannel.new("/chat/online").present(user_id: outsider.id, client_id: "stranger-tab")
      visit("/chat/c/hangout/#{chat_channel.id}")
      expect(section("online")).to have_css("[data-username='stranger']")

      category.set_permissions(admins: :full)
      category.save!
      visit("/chat/c/hangout/#{chat_channel.id}")
      expect(section("role-admins")).to have_css("[data-username='#{admin.username}']")
      expect(list).to have_no_css("[data-username='stranger']")
    end

    it "opens user cards from the list" do
      visit("/chat/c/hangout/#{chat_channel.id}")

      list.find("[data-username='camper'] .concord-member-list__name").click
      expect(page).to have_css(".user-card .user-profile-link", text: "camper")
      expect(page).to have_current_path(%r{/chat/c/hangout/})
      screenshot("member-card")
    end

    it "lists everyone on forum pages" do
      visit("/c/#{category.slug}/#{category.id}")

      expect(list).to have_css("[data-username='camper']")
      expect(list).to have_css("[data-username='stranger']")
    end

    it "counts you online anywhere on the site, not only in chat" do
      visit("/c/#{category.slug}/#{category.id}")
      expect(section("role-admins")).to have_css("[data-username='#{admin.username}']")

      channel_link("text-hangout").click
      expect(page).to have_css(".chat-composer")
      channel_link("forum-#{category.slug}").click
      expect(page).to have_css(".concord-channel-header__name", text: "Lounge")
      expect(section("role-admins")).to have_css("[data-username='#{admin.username}']")
    end

    it "hides and remembers being hidden" do
      visit("/latest")
      expect(page).to have_css(".concord-member-list")

      find(".concord-channel-header [data-action-id='member-list']").click
      expect(page).to have_no_css(".concord-member-list")

      visit("/latest")
      expect(page).to have_css(".concord-channel-header [data-action-id='member-list']")
      expect(page).to have_no_css(".concord-member-list")
    end
  end
end
