# frozen_string_literal: true

RSpec.describe "User nav sidebar" do
  fab!(:current_user) { Fabricate(:admin, username: "alice", refresh_auto_groups: true) }
  fab!(:other_user) { Fabricate(:user, username: "bob", refresh_auto_groups: true) }
  fab!(:group) { Fabricate(:group, name: "cats", has_messages: true) }
  fab!(:group_message) do
    Fabricate(:group_private_message_topic, user: current_user, recipient_group: group)
  end

  let(:panel) { "#d-sidebar .sidebar-sections.user-nav-panel" }
  let(:sidebar_dropdown) { PageObjects::Components::SidebarHeaderDropdown.new }
  let(:manage_user) { I18n.t("admin_js.admin.user.manage_user") }

  before do
    SiteSetting.navigation_menu = "sidebar"
    SiteSetting.sidebar_user_navigation = true
    group.add(current_user)
    sign_in(current_user) unless RSpec.current_example.metadata[:anonymous]
  end

  def section(name)
    "#{panel} .sidebar-section-wrapper[data-section-name='user-nav-#{name}']"
  end

  it "moves profile navigation to the sidebar and shows the Badges tab only once earned" do
    visit("/u/alice/summary")

    expect(page).to have_css(panel)
    expect(page).to have_no_css(".user-navigation-primary")
    expect(page).to have_no_css("#d-sidebar .sidebar__panel-switch-button")
    expect(page).to have_css(".sidebar-filter__input")
    expect(page).to have_no_css(".controls .user-preferences-btn")
    expect(page).to have_css(section("preferences"))

    within(panel) do
      expect(page).to have_link(I18n.t("js.user.summary.title"))
      expect(page).to have_css("[data-section-name='user-nav-messages']")
    end
    expect(page).to have_no_link(I18n.t("js.badges.title"))

    BadgeGranter.grant(Badge.find(Badge::Autobiographer), current_user)

    visit("/u/alice/summary")
    within(panel) { expect(page).to have_link(I18n.t("js.badges.title")) }
  end

  it "keeps the user panel across Activity, Summary and Preferences but not on Latest" do
    visit("/u/alice/activity")

    expect(page).to have_css("#{section("activity")}.sidebar-section--expanded")
    expect(page).to have_no_css(".user-navigation-secondary")

    # Read, Drafts and Bookmarks are gated on the user controller rather than
    # the user model, so they are easy to drop by accident.
    within(section("activity")) do
      %w[
        user.filters.all
        user_action_groups.4
        user_action_groups.5
        user_action_groups.1
        user.read
        drafts.label
        user_action_groups.3
      ].each { |key| expect(page).to have_link(I18n.t("js.#{key}")) }
    end

    find(panel).click_link(I18n.t("js.user.summary.title"))

    expect(page).to have_current_path("/u/alice/summary")
    expect(page).to have_css(
      "#d-sidebar .sidebar-section-link.active[data-link-name='user-nav-summary']",
    )

    visit("/u/alice/preferences/account")
    expect(page).to have_css(panel)

    visit("/latest")
    expect(page).to have_css(
      "#d-sidebar .sidebar-sections:not(.user-nav-panel) .sidebar-section-wrapper",
    )
    expect(page).to have_no_css(panel)
  end

  it "takes staff from a profile to its admin page and keeps the user panel active" do
    visit("/u/bob/summary")

    expect(find(panel)).to have_link(manage_user, href: "/admin/users/#{other_user.id}/bob")
    expect(find("#{section("profile")} .sidebar-section-link", match: :first).text).to eq(
      manage_user,
    )
    # The panel carries it now, so the profile button would be a duplicate.
    expect(page).to have_no_css(".controls .user-admin")

    find(panel).click_link(manage_user)

    expect(page).to have_current_path("/admin/users/#{other_user.id}/bob")
    expect(page).to have_css(panel)
    within(panel) { expect(page).to have_link(I18n.t("js.user.summary.title")) }
    expect(page).to have_css(
      ".sidebar-sections__back-to-forum",
      text: I18n.t("js.sidebar.back_to_forum"),
    )
    expect(page).to have_css(section("preferences"))
    expect(page).to have_no_css(".admin-users.admin-config-page")

    # An href link gets no active state from <LinkTo>, so the panel has to
    # report it, and must keep reporting it on the page's sub-routes.
    expect(page).to have_css(
      "#{panel} .sidebar-section-link.active[data-link-name='user-nav-admin']",
    )
  end

  it "points the back link at admin when the admin area was the entry point" do
    visit("/admin/users/list/active")
    click_link("bob")

    expect(page).to have_current_path("/admin/users/#{other_user.id}/bob")
    expect(page).to have_css(panel)
    expect(page).to have_css(
      ".sidebar-sections__back-to-forum",
      text: I18n.t("js.sidebar.back_to_admin"),
    )
    # Came from the users list, so its header and tabs are the trail back.
    expect(page).to have_css(".admin-users.admin-config-page")
  end

  it "keeps the panel when the admin page hands back to a profile" do
    visit("/admin/users/#{other_user.id}/bob")
    expect(page).to have_css(panel)

    find(panel).click_link(I18n.t("js.user.summary.title"))

    expect(page).to have_current_path("/u/bob/summary")
    expect(page).to have_css(panel)
  end

  it "scopes the messages section to the selected inbox" do
    visit("/u/alice/messages")

    within(section("messages")) do
      %w[
        categories.latest
        user.messages.sent
        user.messages.new
        user.messages.unread
        user.messages.archive
      ].each { |key| expect(page).to have_link(I18n.t("js.#{key}")) }
    end

    # The bar keeps the controls that live in it; only the parts the panel
    # replaces go.
    expect(page).to have_css(".user-navigation-secondary .navigation-controls")
    expect(page).to have_no_css(".user-navigation-secondary .messages-nav a")

    visit("/u/alice/messages/group/cats")

    within(section("messages")) do
      expect(page).to have_link(I18n.t("js.categories.latest"))
      expect(page).to have_no_link(I18n.t("js.user.messages.sent"))
    end
  end

  def link_suffix(name)
    "#{panel} .sidebar-section-link[data-link-name='user-nav-#{name}'] " \
      ".sidebar-section-link-suffix.icon.unread"
  end

  def link_badge(name)
    "#{panel} .sidebar-section-link[data-link-name='user-nav-#{name}'] " \
      ".sidebar-section-link-content-badge"
  end

  it "marks drafts and unread messages, as a dot or a count" do
    # Never read, so it counts as new rather than unread.
    Fabricate(:private_message_post, user: other_user, recipient: current_user)
    Draft.set(current_user, "#{Draft::NEW_TOPIC}_1", 0, { reply: "a draft" }.to_json)

    visit("/u/alice/messages")
    expect(page).to have_css(link_suffix("messages-new"))

    # The count belongs in the suffix, not folded into the label.
    visit("/u/alice/activity")
    expect(page).to have_link(I18n.t("js.drafts.label"))
    expect(page).to have_css(link_suffix("activity-drafts"))

    current_user.user_option.update!(sidebar_show_count_of_new_items: true)

    visit("/u/alice/messages")
    expect(page).to have_css(link_badge("messages-new"), text: "1")
    expect(page).to have_no_css(link_suffix("messages-new"))

    visit("/u/alice/activity")
    expect(page).to have_link(I18n.t("js.drafts.label"))
    expect(page).to have_css(link_badge("activity-drafts"), text: "1")
  end

  it "leaves the counts off someone else's profile, since they track the viewer" do
    Fabricate(:private_message_post, user: other_user, recipient: current_user)

    visit("/u/bob/messages")

    expect(page).to have_css(panel)
    expect(page).to have_no_css(link_suffix("messages-new"))
    expect(page).to have_no_css(link_badge("messages-new"))
  end

  it "hides the horizontal navs on narrow screens, where the menu button serves the panel",
     mobile: true do
    visit("/u/alice/activity")

    expect(page).to have_no_css(".user-navigation-primary")
    expect(page).to have_no_css(".user-navigation-secondary")

    sidebar_dropdown.click

    expect(page).to have_css(
      ".sidebar-sections.user-nav-panel .sidebar-section-link[data-link-name='user-nav-summary']",
    )
  end

  it "switches inbox from the drawer on narrow screens", mobile: true do
    visit("/u/alice/messages")
    sidebar_dropdown.click

    find(".sidebar-sections.user-nav-panel .sidebar-more-section-links-details-summary").click
    find(".fk-d-menu-modal .sidebar-section-link", text: "cats").click

    expect(page).to have_current_path("/u/alice/messages/group/cats")
    # Picking an inbox is a navigation, so the menu gets out of the way.
    expect(page).to have_no_css(".sidebar-hamburger-dropdown")
  end

  it "serves the panel to anonymous visitors", anonymous: true do
    # A brand new user's profile is hidden from anonymous visitors, which would
    # leave the panel with nothing to show.
    SiteSetting.hide_new_user_profiles = false

    visit("/u/bob")

    expect(page).to have_css(panel)
    expect(page).to have_no_css(".user-navigation-primary")
    within(panel) { expect(page).to have_link(I18n.t("js.user.summary.title")) }

    # Everything that depends on who is viewing stays out.
    expect(page).to have_no_css(section("preferences"))
    expect(page).to have_no_css(section("messages"))
    expect(page).to have_no_link(manage_user)

    # Too few links left to be worth filtering.
    expect(page).to have_no_css(".sidebar-filter__input")
  end

  it "drops the messages bar when nothing is left in it" do
    # Someone else's inbox offers no new-message button, and the rest of the bar
    # is what the panel replaced, so the whole thing would be an empty shell.
    visit("/u/bob/messages")

    expect(page).to have_css(section("messages"))
    expect(page).to have_no_css(".user-navigation-secondary")
  end

  it "leaves the horizontal navs alone while the change is off" do
    SiteSetting.sidebar_user_navigation = false

    visit("/u/alice/summary")

    expect(page).to have_css(".user-navigation-primary")
    expect(page).to have_no_css(panel)

    # The admin user route records the entry point on every visit, so the
    # header it drives must stay put while the change is off.
    visit("/u/bob/summary")
    find(".controls .user-admin").click

    expect(page).to have_current_path("/admin/users/#{other_user.id}/bob")
    expect(page).to have_css(".admin-users.admin-config-page")
  end
end
