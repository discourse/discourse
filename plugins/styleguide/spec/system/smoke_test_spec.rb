# frozen_string_literal: true

RSpec.describe "Styleguide Smoke Test" do
  include ThemeScreenshotMarker

  fab!(:admin)

  let(:styleguide) { PageObjects::Pages::Styleguide.new }
  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }

  # keep this hash updated when adding, removing or renaming components
  sections = {
    "syntax" => [
      { href: "/syntax/bem", key: "bem", body: ".section-description h3", body_text: "Modifiers" },
    ],
    "atoms" => [
      {
        href: "/atoms/typography",
        key: "typography",
        body: ".styleguide-example__body h1",
        body_text_key: "js.styleguide.sections.typography.example",
      },
      { href: "/atoms/font-scale", key: "font_scale", body: ".font-up-6" },
      { href: "/atoms/buttons", key: "buttons", body: "button.btn-primary.btn-large" },
      { href: "/atoms/colors", key: "colors", body: ".color-name", body_text: "var(--primary)" },
      { href: "/atoms/icons", key: "icons", body: ".styleguide-icon" },
      { href: "/atoms/forms", key: "forms", body: "form.form-kit #control-username" },
      { href: "/atoms/spinners", key: "spinners", body: ".spinner.small" },
      { href: "/atoms/otp", key: "otp", body: ".d-otp .d-otp-slot" },
      {
        href: "/atoms/date-time-inputs",
        key: "date_time_inputs",
        body: ".calendar-date-time-input .date-picker .pika-table",
      },
      {
        href: "/atoms/dropdowns",
        key: "dropdowns",
        body: ".select-kit.combo-box summary .name",
        body_text: "Orange",
      },
      { href: "/atoms/topic-link", key: "topic_link", body: ".topic-status.--closed" },
      { href: "/atoms/pill", key: "pill", body: ".d-pill" },
      {
        href: "/atoms/segmented-control",
        key: "segmented_control",
        body: ".d-segmented-control__text",
        body_text: "Week",
      },
      {
        href: "/atoms/shortcut",
        key: "shortcut",
        body: "kbd.d-shortcut__key",
        body_text_key: "js.shortcut_modifier_key.enter",
      },
      {
        href: "/atoms/design-variables",
        key: "design_variables",
        body: ".styleguide-design-variables__row[data-variable='--d-border-radius-large']",
      },
    ],
    "molecules" => [
      {
        href: "/molecules/bread-crumbs",
        key: "bread_crumbs",
        body: ".category-breadcrumb .category-breadcrumb__category-selector",
      },
      {
        href: "/molecules/categories",
        key: "categories",
        body: ".badge-category__name",
        body_text: "Fruit",
      },
      {
        href: "/molecules/char-counter",
        key: "char_counter",
        body: ".char-counter__ratio",
        body_text: "0/50",
      },
      { href: "/molecules/combo-button", key: "combo_button", body: "button.d-combo-button-menu" },
      {
        href: "/molecules/context-menu",
        key: "context_menu",
        body: ".context-menu-demo__label",
        body_text_key: "js.styleguide.sections.context_menu.nesting.inner",
      },
      { href: "/molecules/empty-state", key: "empty_state", body: ".empty-state__title" },
      {
        href: "/molecules/menus",
        key: "menus",
        body: "button#menu-instance",
        body_text: "What is this?",
      },
      {
        href: "/molecules/navigation-bar",
        key: "navigation_bar",
        body: ".horizontal-overflow-nav .nav-pills[data-d-scroll-overflow]",
      },
      {
        href: "/molecules/navigation-stacked",
        key: "navigation_stacked",
        body: ".nav-stacked a",
        body_text_key: "js.filters.categories.title",
      },
      { href: "/molecules/post-menu", key: "post_menu", body: ".post-controls button" },
      {
        href: "/molecules/reorderable-list",
        key: "reorderable_list",
        body: "button.d-reorderable-list__handle",
      },
      {
        href: "/molecules/roving-focus",
        key: "roving_focus",
        body: ".roving-demo__toolbar[role='toolbar'] button",
      },
      {
        href: "/molecules/signup-cta",
        key: "signup_cta",
        body: ".signup-cta button",
        body_text_key: "js.signup_cta.sign_up",
      },
      {
        href: "/molecules/multi-select",
        key: "multi_select",
        body: ".d-multi-select-trigger__selection-label",
        body_text: "foo",
      },
      {
        href: "/molecules/toasts",
        key: "toasts",
        body: ".styleguide__component-actions button",
        body_text: "Show default toast",
      },
      {
        href: "/molecules/dialog",
        key: "dialog",
        body: ".styleguide__component-actions button",
        body_text: "Trigger",
      },
      {
        href: "/molecules/drag-and-drop",
        key: "drag_and_drop",
        body: ".styleguide-drag-and-drop__swatches",
      },
      {
        href: "/molecules/tooltips",
        key: "tooltips",
        body: ".fk-d-tooltip__label",
        body_text: "What is this?",
      },
      {
        href: "/molecules/topic-list-item",
        key: "topic_list_item",
        body: ".topic-list-item .raw-topic-link",
        body_text: "Example Topic Title 2000001",
      },
      {
        href: "/molecules/topic-notifications",
        key: "topic_notifications",
        body: "button.topic-notifications-tracking",
        body_text_key: "js.topic.notifications.regular.title",
      },
      {
        href: "/molecules/topic-timer-info",
        key: "topic_timer_info",
        body: ".topic-timer-info .topic-timer-heading",
      },
      {
        href: "/molecules/virtual-list",
        key: "virtual_list",
        body: ".styleguide-virtual-list__row[role='option']",
      },
      { href: "/molecules/tabs", key: "tabs", body: ".d-tabs [role='tab']", body_text: "Overview" },
      {
        href: "/molecules/overflow-controls",
        key: "overflow_controls",
        body: ".styleguide-overflow-controls__chip",
        body_text: "Overview",
      },
    ],
    "organisms" => [
      { href: "/organisms/post", key: "post", body: "article.boxed .cooked" },
      {
        href: "/organisms/post-list",
        key: "post_list",
        body: ".styleguide-post-list-item .post-list-item__details",
      },
      {
        href: "/organisms/post-oneboxes",
        key: "post_oneboxes",
        body: "aside.onebox.githubpullrequest",
      },
      { href: "/organisms/topic-map", key: "topic_map", body: ".topic-map__views-trigger" },
      {
        href: "/organisms/topic-footer-buttons",
        key: "topic_footer_buttons",
        body: "#topic-footer-button-share-and-invite",
      },
      { href: "/organisms/topic-list", key: "topic_list", body: "th.topic-list-data.posters" },
      {
        href: "/organisms/basic-topic-list",
        key: "basic_topic_list",
        body: ".topic-list-body .raw-topic-link",
        body_text: "Example Topic Title 2000001",
      },
      {
        href: "/organisms/categories-list",
        key: "categories_list",
        body: ".category-list a.category-title-link",
      },
      { href: "/organisms/chat", key: "chat", body: "textarea.chat-composer__input" },
      {
        href: "/organisms/docked-composer",
        key: "docked_composer",
        body: ".docked-composer button.docked-composer__submit-btn",
      },
      {
        href: "/organisms/modal",
        key: "modal",
        body: ".styleguide__component-sample button",
        body_text_key: "js.styleguide.sections.modal.open",
      },
      {
        href: "/organisms/navigation",
        key: "navigation",
        body: ".navigation-container .category-breadcrumb",
      },
      {
        href: "/organisms/site-header",
        key: "site_header",
        body: "header.d-header a.topic-link",
        body_text: "Example Topic Title 2000001",
      },
      {
        href: "/organisms/more-topics",
        key: "more_topics",
        body: ".more-topics__list .raw-topic-link",
        body_text: "Suggested Topic 1",
      },
    ],
  }

  before do
    SiteSetting.styleguide_enabled = true
    sign_in(admin)
  end

  # this test will check if the index page is rendering correctly and also ensures that all component pages are
  # declared in the sections hash above
  it "renders the index page correctly and collect information about the available page" do
    visit "/styleguide"
    expect(styleguide).to have_heading(I18n.t("js.styleguide.title"))

    existing_sections = {}
    page
      .all(".sidebar-sections.styleguide-panel .sidebar-section[data-section-name]")
      .each do |section_node|
        # Keyed on the section name rather than the header's text: the name is the contract the
        # panel actually declares, where the text depends on translation and on casing applied
        # by the stylesheet.
        section = section_node["data-section-name"].delete_prefix("styleguide-category-")

        existing_sections[section] ||= []
        items = existing_sections[section]

        section_node
          .all(".sidebar-section-link")
          .each do |link|
            items << {
              title: link.find(".sidebar-section-link-content-text").text.strip,
              href: link[:href],
            }
          end
      end

    expect(existing_sections.keys).to match_array(sections.keys)

    sections.each do |section, items|
      items.each do |item|
        existing_items = existing_sections[section]
        title = section_title(item)
        existing_item = existing_items.find { |i| i[:title] == title }

        expect(existing_item).not_to be_nil, "Item #{title} not declared in section #{section}"
        expect(existing_item[:href]).to end_with(item[:href])

        expect(existing_items.size).to eq(items.size),
        "Section #{section} has a different number of items declared then what was found in the index page"
      end
    end
  end

  it "shows the not found page for a section that does not exist" do
    visit "/styleguide/molecules/does-not-exist"

    expect(page).to have_css(".page-not-found")
    expect(styleguide).to have_no_heading(I18n.t("js.styleguide.title"))
  end

  it "shows the reader the trail back to the styleguide index" do
    visit "/styleguide/atoms/buttons"

    expect(styleguide).to have_breadcrumb(I18n.t("js.styleguide.title"))
    expect(styleguide).to have_breadcrumb(I18n.t("js.styleguide.sections.buttons.title"))
  end

  it "renders the drag and drop examples" do
    visit "/styleguide/molecules/drag-and-drop"

    expect(styleguide).to have_heading(I18n.t("js.styleguide.sections.drag_and_drop.title"))
    # The first group renders by default; the rest are behind the group subnav.
    expect(page).to have_css("[data-test-styleguide-group='basics']")
    expect(page).to have_css(".styleguide-drag-and-drop__zone")
    screenshot_marker(label: "styleguide-drag-and-drop")
  end

  # Asserting on each group's own markup, not just its wrapper: the wrapper
  # renders before a broken example inside it throws, so a wrapper-only check
  # passes for a group whose examples never mounted.
  # rubocop:disable Discourse/NoIterationOverRSpecDefinitions
  {
    "basics" => ".styleguide-drag-and-drop__swatches",
    "sources" => ".styleguide-drag-and-drop__grip",
    "targets" => ".styleguide-drag-and-drop__zone.--inner",
    "outside" => ".styleguide-drag-and-drop__zone",
    "reacting" => %w[.styleguide-drag-and-drop__panel .styleguide-drag-and-drop__folder],
    "resize" => ".styleguide-drag-and-drop__resizable",
    "gestures" => ".styleguide-drag-and-drop__knob",
  }.each_slice(4) do |groups|
    it "renders the #{groups.map(&:first).join(", ")} drag and drop examples" do
      first_group = groups.first.first
      visit "/styleguide/molecules/drag-and-drop?group=#{first_group}"

      groups.each do |group, selectors|
        find("[data-test-styleguide-subnav-link='#{group}']").click if group != first_group
        expect(page).to have_current_path("/styleguide/molecules/drag-and-drop?group=#{group}")
        expect(page).to have_css("[data-test-styleguide-group='#{group}']")
        Array(selectors).each { |selector| expect(page).to have_css(selector) }
      end
    end
  end

  # rubocop:enable Discourse/NoIterationOverRSpecDefinitions

  it "labels each drag and drop example with what it demonstrates" do
    visit "/styleguide/molecules/drag-and-drop?group=resize"

    # The separator and the handles are components; the raw edge is a modifier.
    expect(page).to have_css(".styleguide-example__kind", count: 3)
  end

  it "renders the dwell example collapsed and open" do
    visit "/styleguide/molecules/drag-and-drop?group=reacting"

    expect(page).to have_css(".styleguide-drag-and-drop__folder")
    expect(page).to have_no_css(".styleguide-drag-and-drop__folder.--open")
    if ENV["TAKE_SCREENSHOTS"] == "1"
      page.scroll_to(find(".styleguide-drag-and-drop__folder"), align: :center)
    end
    screenshot_marker(label: "styleguide-drag-and-drop-dwell")

    find(".styleguide-drag-and-drop__folder-toggle").click
    expect(page).to have_css(".styleguide-drag-and-drop__folder.--open")
    expect(page).to have_css(".styleguide-drag-and-drop__folder-row", count: 3)
    if ENV["TAKE_SCREENSHOTS"] == "1"
      page.scroll_to(find(".styleguide-drag-and-drop__folder"), align: :center)
    end
    screenshot_marker(label: "styleguide-drag-and-drop-dwell-open")
  end

  it "renders the tabs examples" do
    visit "/styleguide/molecules/tabs"

    expect(styleguide).to have_heading(I18n.t("js.styleguide.sections.tabs.title"))
    expect(page).to have_css(".d-tabs [role='tablist']", count: 4)
    expect(page).to have_css(".d-tabs [role='tab'][aria-selected='true']", count: 4)
    expect(page).to have_css(".styleguide-tabs.--vertical [aria-orientation='vertical']")
    expect(page).to have_css(".styleguide-tabs.--narrow .d-overflow-controls__btn.--right")
    screenshot_marker(label: "styleguide-tabs")
  end

  it "renders the overflow controls examples" do
    visit "/styleguide/molecules/overflow-controls"

    expect(styleguide).to have_heading(I18n.t("js.styleguide.sections.overflow_controls.title"))
    expect(page).to have_css(".d-overflow-controls", count: 4)
    expect(page).to have_css(".d-overflow-controls__btn.--right", minimum: 3)
    expect(page).to have_css(".d-overflow-controls__btn.--down")
    expect(page).to have_css(".d-overflow-controls.--owned-scroller ul[data-d-scroll-overflow]")
    screenshot_marker(label: "styleguide-overflow-controls")
  end

  it "renders the overflowing navigation bar example" do
    visit "/styleguide/molecules/navigation-bar"

    expect(page).to have_css(
      ".horizontal-overflow-nav .d-overflow-controls__btn.horizontal-overflow-nav__scroll-right",
    )
    expect(page).to have_css(".horizontal-overflow-nav .nav-pills[data-d-scroll-overflow]")
    screenshot_marker(label: "styleguide-navigation-bar-overflow")
  end

  it "renders the index page correctly on a site with no default color schemes" do
    SiteSetting.default_theme_id = Fabricate(:theme).id
    visit "/styleguide"

    expect(styleguide).to have_heading(I18n.t("js.styleguide.title"))
    # There is nothing to switch to, so the selector hides itself rather than offering a no-op.
    expect(styleguide).to have_no_color_selector
  end

  def section_title(item)
    I18n.t("js.styleguide.sections.#{item[:key]}.title")
  end

  def expect_no_render_errors_since(log_offset, section:)
    errors =
      $system_browser_logger
        .logs
        .drop(log_offset)
        .filter_map do |log|
          next if log[:level] != "error" || failed_demo_resource?(log)

          log[:stack] || log[:message]
        end
    expect(errors).to be_empty, "#{section}: #{errors.join("\n")}"
  end

  def failed_demo_resource?(log)
    # Network failures from demo media aren't render exceptions.
    log[:source] == "console-api" && log[:message].start_with?("Failed to load resource:")
  end

  # Sample direct section URLs and exercise the same section renderer through the sidebar
  # for the remaining entries. Each tour stays within a single sidebar category.
  # rubocop:disable Discourse/NoIterationOverRSpecDefinitions
  sections.each do |section, items|
    items.each_slice(5) do |items_in_tour|
      titles = items_in_tour.pluck(:key).join(", ")
      it "renders #{section} sections: #{titles}" do
        items_in_tour.each_with_index do |item, index|
          path = "/styleguide#{item[:href]}"
          log_offset = $system_browser_logger.logs.size
          if index.zero?
            visit path
          else
            sidebar.click_link_in_section(
              "styleguide-category-#{section}",
              "styleguide-section-#{File.basename(item[:href])}",
            )
          end

          expect(page).to have_current_path(path)
          expect(styleguide).to have_heading(section_title(item))
          body_text = item[:body_text_key] ? I18n.t(item[:body_text_key]) : item[:body_text]
          expect(styleguide).to have_section_body(item[:body], text: body_text)
          expect_no_render_errors_since(log_offset, section: item[:href])
        end
      end
    end
  end
  # rubocop:enable Discourse/NoIterationOverRSpecDefinitions

  context "when the styleguide is enabled for everyone" do
    before do
      Capybara.reset_sessions!
      SiteSetting.styleguide_allowed_groups = Group::AUTO_GROUPS[:anonymous_users]
    end

    it "renders a page using HighlightedCode for anonymous users" do
      visit "/styleguide/atoms/font-scale"
      expect(styleguide).to have_heading(I18n.t("js.styleguide.sections.font_scale.title"))
      expect(page).to have_css("code.hljs")
    end
  end

  context "when the styleguide is only enabled for staff" do
    before { SiteSetting.styleguide_allowed_groups = Group::AUTO_GROUPS[:staff] }

    it "denies access to regular users" do
      user = Fabricate(:user)
      sign_in(user)
      visit "/styleguide"
      expect(page).to have_content(I18n.t("page_not_found.title"))
    end

    it "allows access to staff users" do
      moderator = Fabricate(:moderator)
      sign_in(moderator)
      visit "/styleguide"
      expect(styleguide).to have_heading(I18n.t("js.styleguide.title"))
    end
  end
end
