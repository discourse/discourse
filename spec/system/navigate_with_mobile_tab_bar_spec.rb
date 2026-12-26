# frozen_string_literal: true

RSpec.describe "Navigate with mobile tab bar", mobile: true do
  with_select_controls(false)

  fab!(:current_user) { Fabricate(:admin, username: "alice", refresh_auto_groups: true) }
  fab!(:other_user) { Fabricate(:user, username: "bob", refresh_auto_groups: true) }

  let(:tab_bar) { PageObjects::Components::MobileTabBar.new }
  let(:user_menu) { PageObjects::Components::UserMenu.new }
  let(:forum_sidebar) { PageObjects::Components::SidebarHeaderDropdown.new }
  let(:admin_menu) { ".sidebar-hamburger-dropdown .sidebar-sections.admin-panel" }
  let(:admin_page) { ".admin-menu .sidebar-panel-page" }
  let(:forum_menu) do
    ".sidebar-hamburger-dropdown .sidebar-section-wrapper[data-section-name='community']"
  end

  before do
    SiteSetting.mobile_footer_navigation = true
    SiteSetting.chat_enabled = false if SiteSetting.respond_to?(:chat_enabled)
    SiteSetting.hide_new_user_profiles = false
    sign_in(current_user)
  end

  # parity: navigation.pbc.admin-menu
  it "takes the user back to where they left each section" do
    SiteSetting.mobile_footer_navigation_tabs = "main|admin"

    visit("/latest")

    expect(tab_bar).to have_tabs("main", "admin")
    expect(tab_bar).to have_active_tab("main")
    expect(page).to have_no_css(".hamburger-dropdown")

    tab_bar.click_tab("admin")

    expect(page).to have_current_path("/admin/menu")
    expect(tab_bar).to have_active_tab("admin")

    find("#{admin_page} .sidebar-section-link", text: "Appearance").click

    expect(page).to have_current_path("/admin/features/appearance")

    tab_bar.click_tab("main")

    expect(page).to have_current_path("/latest")

    tab_bar.click_tab("admin")

    expect(page).to have_current_path("/admin/features/appearance")

    tab_bar.click_tab("admin")

    expect(page).to have_current_path("/admin/menu")
  end

  it "offers forum links without duplicating tabs, and opens search outside every section" do
    visit("/latest")

    tab_bar.open_menu

    expect(page).to have_css(forum_menu)
    expect(page).to have_css("#{forum_menu} .sidebar-section-link[data-link-name='review']")
    expect(page).to have_css("#{forum_menu} .sidebar-section-link[data-link-name='invite']")
    expect(page).to have_no_css(".sidebar-section-link[data-link-name='everything']")
    expect(page).to have_no_css(".sidebar-section-link[data-link-name='admin']")

    forum_sidebar.click_outside
    expect(forum_sidebar).to be_hidden

    find(".d-header-icons .search-dropdown").click

    expect(page).to have_current_path("/search")
    expect(tab_bar).to have_no_active_tab
  end

  it "offers the user's drafts from the create button" do
    Draft.set(current_user, Draft::NEW_TOPIC, 0, { reply: "an unfinished thought" }.to_json)
    current_user.user_stat.update!(draft_count: 1)

    visit("/latest")

    tab_bar.click_create

    expect(tab_bar).to have_create_actions("New topic", "New personal message", "Drafts (1)")

    tab_bar.click_create_action("Drafts (1)")

    expect(page).to have_current_path("/u/#{current_user.username}/activity/drafts")
  end

  it "keeps the selected filter in view when the filters overflow" do
    SiteSetting.top_menu = "latest|new|hot|categories|top|read|posted|bookmarks"

    visit("/latest")
    PageObjects::Pages::Discovery.new.nav_item("bookmarks").click

    expect(tab_bar).to have_visible_active_filter("bookmarks")
    page.refresh
    expect(tab_bar).to have_visible_active_filter("bookmarks")

    resize_window(width: 320) { expect(tab_bar).to have_visible_active_filter("bookmarks") }
  end

  it "holds the topic list's views and less frequent actions beside the tab bar" do
    Fabricate(:post)
    topic_list = PageObjects::Components::TopicList.new

    visit("/latest")

    expect(page).to have_css(".mobile-tab-bar__views #navigation-bar .nav-item_latest a.active")
    expect(page).to have_css(".category-breadcrumb:not(.hidden) .category-drop")
    expect(page).to have_no_css(".navigation-controls .bulk-select")

    within(".mobile-tab-bar__views") do
      expect(page).to have_css(".navigation-options__bulk-select .d-icon-list")
      click_button(I18n.t("js.topics.bulk.select"))
    end

    expect(topic_list).to have_bulk_select_enabled

    PageObjects::Pages::Discovery.new.nav_item("categories").click

    expect(page).to have_current_path("/categories")
    expect(page).to have_css("#create-category", text: "New category")
    expect(page).to have_no_css(".category-breadcrumb")

    find(".mobile-tab-bar__views .navigation-options__trigger").click

    expect(page).to have_css(".navigation-options__reorder-categories")
    expect(page).to have_no_css(".navigation-options__bulk-select")
  end

  it "dismisses new and unread topics from the options beside the list's views" do
    current_user.user_option.update!(new_topic_duration_minutes: User::NewTopicDuration::ALWAYS)
    Fabricate.times(2, :post)
    unread = Fabricate(:post).topic
    Fabricate(:post, topic: unread)
    TopicUser.update_last_read(current_user, unread.id, 1, 1, 0)
    TopicUser.change(
      current_user.id,
      unread.id,
      notification_level: TopicUser.notification_levels[:tracking],
    )
    topic_list = PageObjects::Components::TopicList.new

    visit("/unread")

    expect(topic_list).to have_topic(unread)
    expect(page).to have_no_css(".dismiss-container-top")

    find(".mobile-tab-bar__views .navigation-options__trigger").click
    find(".navigation-options__dismiss-read").click
    find("#dismiss-read-confirm").click

    expect(topic_list).to have_no_topics

    visit("/new")

    expect(topic_list).to have_topics
    expect(page).to have_no_css(".dismiss-container-top")

    find(".mobile-tab-bar__views .navigation-options__trigger").click
    find(".navigation-options__dismiss-new").click

    expect(topic_list).to have_no_topics
  end

  it "keeps the list's own controls on a tag intersection, which has no views beside the tabs" do
    SiteSetting.tagging_enabled = true
    sour = Fabricate(:tag, name: "sour")
    tangy = Fabricate(:tag, name: "tangy")
    Fabricate(:topic, tags: [sour, tangy])

    visit("/tags/intersection/sour/tangy")

    expect(page).to have_no_css(".mobile-tab-bar__views #navigation-bar")
    expect(page).to have_css(".navigation-controls .bulk-select")
  end

  it "fixes category positions only after admins save an order from the category list" do
    SiteSetting.fixed_category_positions = false

    visit("/categories")
    find(".mobile-tab-bar__views .navigation-options__trigger").click

    expect(page).to have_css(
      ".navigation-options__page-layout[href*='/admin/config/category-management/settings?filter=category_page_style']",
    )

    find(".navigation-options__reorder-categories").click

    expect(page).to have_css(".reorder-categories")
    expect(SiteSetting.fixed_category_positions).to eq(false)

    page.refresh

    expect(page).to have_css(".mobile-tab-bar__views .navigation-options__trigger")
    expect(SiteSetting.fixed_category_positions).to eq(false)

    find(".mobile-tab-bar__views .navigation-options__trigger").click
    find(".navigation-options__reorder-categories").click
    find(".d-modal .modal-close").click

    expect(page).to have_no_css(".reorder-categories")
    try_until_success { expect(SiteSetting.fixed_category_positions).to eq(false) }

    find(".mobile-tab-bar__views .navigation-options__trigger").click
    find(".navigation-options__reorder-categories").click
    first(".reorder-categories .move-down").click
    find(".d-modal__footer .btn-primary").click

    expect(page).to have_no_css(".reorder-categories")
    expect(SiteSetting.fixed_category_positions).to eq(true)
  end

  it "keeps title editing on the topic page when the title docks" do
    SiteSetting.edit_all_topic_groups = Group::AUTO_GROUPS[:trust_level_0]
    topic = Fabricate(:post, user: Fabricate(:user), raw: "Scrollable post content\n\n" * 50).topic
    topic_page = PageObjects::Pages::Topic.new
    sign_in(other_user)

    topic_page.visit_topic(topic)

    expect(topic_page).to have_topic_title(topic.title)

    page.execute_script("window.scrollTo(0, document.body.scrollHeight)")
    within(".d-header .header-title") do
      expect(page).to have_no_css(".d-icon-pencil")
      click_link(topic.title)
    end

    topic_page.click_topic_edit_title

    expect(topic_page).to have_topic_title_editor
  end

  it "gives the docked title room on scroll down and brings the header buttons back on scroll up" do
    topic = Fabricate(:post, raw: "Scrollable post content\n\n" * 50).topic
    page.driver.with_browser_page { |browser_page| browser_page.clock.install }
    actions = ".d-header .search-dropdown, .d-header #toggle-current-user"
    back = ".d-header .mobile-tab-bar-back"
    docked_title = ".d-header .header-title .topic-link"
    visit(topic.url)

    expect(page).to have_css(back)
    expect(page).to have_css(actions, count: 2)

    # Advance through the scroll-direction service's post-transition pause.
    page.driver.with_browser_page { |browser_page| browser_page.clock.fast_forward(1100) }
    page.execute_script("window.scrollTo(0, 700)")
    expect(page).to have_css(docked_title, text: topic.title)
    expect(page).to have_no_css(actions)
    expect(page).to have_css(back)
    expect(page).to have_no_css(".d-header .title")

    page.execute_script(
      "document.querySelector('.mobile-tab-bar__menu').focus({ preventScroll: true })",
    )
    page.send_keys(:tab)
    expect(page).to have_css(".mobile-tab-bar.--tucked :focus-visible")
    expect(page).to have_css(actions, count: 2)

    page.execute_script("document.activeElement.blur()")
    expect(page).to have_no_css(actions)

    page.execute_script("window.scrollBy(0, -150)")
    expect(page).to have_css(actions, count: 2)
    expect(page).to have_css(docked_title, text: topic.title)
    expect(page).to have_css(back)
  end

  it "keeps title editing on the nested topic page when the title docks" do
    SiteSetting.nested_replies_enabled = true
    topic = Fabricate(:post, user: current_user, raw: "Scrollable post content\n\n" * 50).topic
    Fabricate(:nested_topic, topic:)
    nested_view = PageObjects::Pages::NestedView.new

    nested_view.visit_nested(topic)
    nested_view.scroll_past_topic_title
    within(".d-header .header-title") do
      expect(page).to have_no_css(".d-icon-pencil")
      click_link(topic.title)
    end

    nested_view.click_edit_topic

    expect(nested_view).to have_topic_title_editor
  end

  it "lets the user reply to the topic they're reading from the create button" do
    topic = Fabricate(:post).topic

    visit(topic.url)
    tab_bar.click_create

    expect(tab_bar).to have_create_actions("Reply to topic", "New topic", "New personal message")

    tab_bar.click_create_action("Reply to topic")

    expect(page).to have_css("#reply-control.open .composer-action-title", text: topic.title)
  end

  it "tucks the list's views away while scrolling down, and brings them back on the way up" do
    Fabricate.times(12, :post)
    page.driver.with_browser_page { |browser_page| browser_page.clock.install }

    visit("/latest")

    expect(page).to have_css(".mobile-tab-bar__views #navigation-bar")
    expect(page).to have_no_css(".mobile-tab-bar.--views-tucked")

    # Advance through the scroll-direction service's post-transition pause.
    page.driver.with_browser_page { |browser_page| browser_page.clock.fast_forward(1100) }
    page.execute_script("window.scrollTo(0, 500)")

    expect(page).to have_css(".mobile-tab-bar.--views-tucked")

    find(".mobile-tab-bar__menu").send_keys(%i[shift tab])
    expect(page).to have_css(".mobile-tab-bar__views :focus-visible")
    expect(find(".mobile-tab-bar__views")).to match_style("opacity" => "1")

    page.execute_script("window.scrollTo(0, 200)")

    expect(page).to have_no_css(".mobile-tab-bar.--views-tucked")
  end

  it "docks the topic's progress at the end of the posts like default mobile navigation" do
    SiteSetting.suggested_topics = 10
    topic = Fabricate(:topic)
    Fabricate.times(8, :post, topic: topic)
    Fabricate.times(10, :post)

    visit("#{topic.url}/8")

    expect(page).to have_css(
      "#topic-progress-wrapper #topic-progress .nums",
      text: "8 / 8",
      normalize_ws: true,
    )
    expect(page).to have_css(".more-topics__container .topic-list-item")

    page.execute_script(<<~JS)
      document.body.dispatchEvent(new WheelEvent("wheel"));
      window.scrollTo(0, document.documentElement.scrollHeight);
    JS

    try_until_success do
      bottom =
        find("#topic-progress-wrapper", visible: :all).evaluate_script(
          "this.getBoundingClientRect().bottom",
        )
      expect(bottom).to be <= 0
    end

    page.execute_script("window.scrollTo(0, 0)")

    try_until_success do
      rect =
        find("#topic-progress-wrapper").evaluate_script("this.getBoundingClientRect().toJSON()")
      expect(rect["top"]).to be > 0
      expect(rect["bottom"]).to be <= page.evaluate_script("window.innerHeight")
    end
  end

  it "shows topic progress only after the first reply, even with pin history" do
    sign_in(other_user)
    topic = Fabricate(:post, raw: "Scrollable post content\n\n" * 50).topic
    Fabricate(:small_action, topic: topic, action_code: "pinned.enabled")

    visit(topic.url)

    expect(page).to have_css(".mobile-tab-bar.--no-tabs .mobile-tab-bar__menu")
    expect(page).to have_no_css(".mobile-tab-bar__views #topic-progress-wrapper", visible: :all)
    expect(page).to have_no_css("#topic-progress")

    Fabricate(:post, topic: topic)
    page.refresh

    expect(page).to have_css(".mobile-tab-bar__views #topic-progress")
  end

  it "keeps the timeline between the footer actions while reading when Topics is the only section" do
    sign_in(other_user)
    topic = Fabricate(:topic)
    Fabricate.times(12, :post, topic: topic)
    Fabricate(:topic_user, user: other_user, topic: topic, last_read_post_number: 8)
    progress = ".mobile-tab-bar__menu + .mobile-tab-bar__views #topic-progress"

    visit("#{topic.url}/1")

    expect(page).to have_css("#{progress} .nums", text: "1 / 12", normalize_ws: true)
    expect(page).to have_css(".mobile-tab-bar__views .progress-back")
    center_offset = find(progress).evaluate_script(<<~JS)
        this.getBoundingClientRect().x + this.getBoundingClientRect().width / 2 - window.innerWidth / 2
      JS
    expect(center_offset).to be_within(1).of(0)
    expect(page).to have_css(".mobile-tab-bar__views + .mobile-tab-bar__create")
    expect(page).to have_css("#topic-progress", count: 1, visible: :all)

    find(progress).send_keys(:enter)
    find(".timeline-fullscreen .now-date").click

    expect(page).to have_no_css(".timeline-fullscreen")
    expect(page).to have_css("#{progress} .nums", text: "12 / 12", normalize_ws: true)
  end

  it "offers a new topic only where the topic list would" do
    SiteSetting.hide_disabled_create_topic_button = true
    SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:everyone]
    category = Fabricate(:category)
    category.set_permissions(everyone: :readonly)
    category.save!
    sign_in(other_user)

    visit(category.url)

    expect(page).to have_css(".mobile-tab-bar__create[aria-label='New personal message']")
  end

  it "lets moderators who manage categories reorder them once their positions are fixed" do
    SiteSetting.moderators_manage_categories = true
    SiteSetting.fixed_category_positions = true
    sign_in(Fabricate(:moderator, refresh_auto_groups: true))

    visit("/categories")
    within(".mobile-tab-bar__views") { click_button(I18n.t("js.categories.reorder.title")) }

    expect(page).to have_css(".reorder-categories")
  end

  it "lets the user start a topic in the category they're looking at from the create button" do
    category = Fabricate(:category)
    visit(category.url)

    expect(page).to have_css(".navigation-container")
    expect(page).to have_no_css("#create-topic")

    tab_bar.click_create

    expect(tab_bar).to have_create_actions("New topic", "New personal message")

    tab_bar.click_create_action("New topic")

    expect(page).to have_css("#reply-control.open")
    expect(PageObjects::Components::SelectKit.new(".category-chooser")).to have_selected_value(
      category.id,
    )
  end

  it "keeps the full logo and lets users return to their list with Back or the active tab" do
    category = Fabricate(:category)
    topic = Fabricate(:post, topic: Fabricate(:topic, category:)).topic
    visit(category.url)

    expect(page).to have_css(".d-header .title:not(.title--minimized)")
    expect(page).to have_no_css(".mobile-tab-bar-back")

    PageObjects::Components::TopicList.new.visit_topic(topic)

    expect(page).to have_css(".mobile-tab-bar-back")
    expect(PageObjects::Pages::Topic.new).to have_topic_title(topic.title)
    expect(page).to have_no_css(".d-header .extra-info-wrapper")
    expect(page).to have_css(".d-header .title:not(.title--minimized)")

    find(".mobile-tab-bar-back").click

    expect(page).to have_current_path(category.url)

    PageObjects::Components::TopicList.new.visit_topic(topic)
    expect(page).to have_current_path(topic.url)
    expect(page).to have_css("html.mobile-tab-bar-nested")

    tab_bar.click_tab("main")

    expect(page).to have_current_path(category.url)
  end

  it "shows the admin page title and back button in the header after a direct visit" do
    visit("/admin/users")

    expect(page).to have_css(".mobile-tab-bar-back")
    expect(page).to have_css(".d-header .mobile-tab-bar-title", text: "All users")
    expect(page).to have_no_css(".d-page-header__title", visible: :visible)

    find(".mobile-tab-bar-back").click

    expect(page).to have_current_path("/admin/menu")
    expect(page).to have_no_css(".mobile-tab-bar-back")
    expect(page).to have_css(".d-header .title:not(.title--minimized)")
  end

  it "leaves pages of their own outside the topics section" do
    visit("/filter")

    expect(tab_bar).to have_no_active_tab

    visit("/g")

    expect(tab_bar).to have_no_active_tab

    visit(
      "/c/#{Category.find(SiteSetting.uncategorized_category_id).slug}/#{SiteSetting.uncategorized_category_id}",
    )

    expect(tab_bar).to have_active_tab("main")
  end

  it "keeps profile navigation on the page, outside every section" do
    visit("/u/bob/summary")

    expect(tab_bar).to have_no_active_tab
    expect(page).to have_css(".user-navigation-primary")

    visit("/u/alice/summary")

    expect(page).to have_css(".user-navigation-primary")

    tab_bar.open_menu

    expect(page).to have_css(forum_menu)
  end

  it "offers the forum menu on the admin page and keeps tab destinations after opening a profile" do
    visit("/admin/menu")

    expect(page).to have_css("#{admin_page} .sidebar-section-link", text: "Dashboard")

    tab_bar.open_menu

    expect(page).to have_css(forum_menu)
    expect(page).to have_no_css(admin_menu)
    expect(page).to have_css("#{admin_page} .sidebar-section-link", text: "Dashboard")

    forum_sidebar.click_outside
    expect(forum_sidebar).to be_hidden

    user_menu.open.click_profile_tab.click_summary

    expect(page).to have_current_path("/u/#{current_user.username}/summary")
    expect(tab_bar).to have_no_active_tab
    expect(page).to have_no_css(".mobile-tab-bar-back")
    expect(page).to have_no_css(".mobile-tab-bar-title")

    tab_bar.click_tab("main")

    expect(page).to have_no_current_path(%r{\A/u/})
    expect(tab_bar).to have_active_tab("main")

    tab_bar.click_tab("admin")

    expect(page).to have_current_path("/admin/menu")
  end

  it "keeps notifications and the profile tab together in the user menu" do
    visit("/latest")

    expect(page).to have_css("#toggle-current-user img.avatar")

    user_menu.open

    expect(page).to have_css("#user-menu-button-all-notifications")
    expect(page).to have_css("#user-menu-button-profile")
  end

  it "puts the topic views between separate actions when Topics is the only section" do
    sign_in(other_user)

    visit("/latest")

    expect(page).to have_css(".mobile-tab-bar__menu + .mobile-tab-bar__views #navigation-bar")
    expect(page).to have_no_css(".mobile-tab-bar__tabs")
    expect(page).to have_css(".mobile-tab-bar__views + .mobile-tab-bar__create")
    expect(page).to have_css("#toggle-current-user img.avatar")
    expect(page).to have_no_css(".hamburger-dropdown")

    visit("/g")
    expect(tab_bar).to have_no_views
    tab_bar.open_menu
    find("#{forum_menu} .sidebar-section-link[data-link-name='everything']").click

    expect(page).to have_current_path("/latest")
  end
end
