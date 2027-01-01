# frozen_string_literal: true

RSpec.describe "Styleguide Smoke Test" do
  include ThemeScreenshotMarker

  fab!(:admin)

  let(:styleguide) { PageObjects::Pages::Styleguide.new }
  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }

  # keep this hash updated when adding, removing or renaming components
  sections = {
    "syntax" => [
      {
        href: "/syntax/bem",
        title: "BEM",
        body: ".section-description h3",
        body_text: "Modifiers",
      },
    ],
    "atoms" => [
      {
        href: "/atoms/typography",
        title: "Typography",
        body: ".styleguide-example__body h1",
        body_text: "Welcome to Discourse",
      },
      { href: "/atoms/font-scale", title: "Font System", body: ".font-up-6" },
      { href: "/atoms/buttons", title: "Buttons", body: "button.btn-primary.btn-large" },
      { href: "/atoms/colors", title: "Colors", body: ".color-name", body_text: "var(--primary)" },
      { href: "/atoms/icons", title: "Icons", body: ".styleguide-icon" },
      { href: "/atoms/spinners", title: "Spinners", body: ".spinner.small" },
      { href: "/atoms/otp", title: "OTP", body: ".d-otp .d-otp-slot" },
      {
        href: "/atoms/date-time-inputs",
        title: "Date/Time inputs",
        body: ".calendar-date-time-input .date-picker .pika-table",
      },
      {
        href: "/atoms/dropdowns",
        title: "Dropdowns",
        body: ".select-kit.combo-box summary .name",
        body_text: "Orange",
      },
      { href: "/atoms/topic-link", title: "Topic Link and Status", body: ".topic-status.--closed" },
      { href: "/atoms/pill", title: "Pill", body: ".d-pill" },
      {
        href: "/atoms/segmented-control",
        title: "Segmented Control (Button toggle group)",
        body: ".d-segmented-control__text",
        body_text: "Week",
      },
      {
        href: "/atoms/shortcut",
        title: "Shortcut",
        body: "kbd.d-shortcut__key",
        body_text: "Enter",
      },
      {
        href: "/atoms/design-variables",
        title: "Design variables",
        body: ".styleguide-design-variables__row[data-variable='--d-border-radius-large']",
      },
    ],
    "molecules" => [
      {
        href: "/molecules/bread-crumbs",
        title: "Bread Crumbs",
        body: ".category-breadcrumb .category-breadcrumb__category-selector",
      },
      {
        href: "/molecules/categories",
        title: "Categories",
        body: ".badge-category__name",
        body_text: "Fruit",
      },
      {
        href: "/molecules/char-counter",
        title: "Character Counter",
        body: ".char-counter__ratio",
        body_text: "0/50",
      },
      {
        href: "/molecules/combo-button",
        title: "Combo Button",
        body: "button.d-combo-button-menu",
      },
      {
        href: "/molecules/context-menu",
        title: "Context menu",
        body: ".context-menu-demo__label",
        body_text: "Inner surface",
      },
      { href: "/molecules/empty-state", title: "Empty State", body: ".empty-state__title" },
      {
        href: "/molecules/menus",
        title: "Menus",
        body: "button#menu-instance",
        body_text: "What is this?",
      },
      {
        href: "/molecules/navigation-bar",
        title: "Navigation Bar",
        body: ".horizontal-overflow-nav .nav-pills[data-d-scroll-overflow]",
      },
      {
        href: "/molecules/navigation-stacked",
        title: "Navigation Stacked",
        body: ".nav-stacked a",
        body_text: "Categories",
      },
      { href: "/molecules/post-menu", title: "Post Menu", body: ".post-controls button" },
      {
        href: "/molecules/reorderable-list",
        title: "Reorderable list",
        body: "button.d-reorderable-list__handle",
      },
      {
        href: "/molecules/roving-focus",
        title: "Roving focus",
        body: ".roving-demo__toolbar[role='toolbar'] button",
      },
      { href: "/molecules/select", title: "Select", body: ".select-examples__control .d-select" },
      {
        href: "/molecules/signup-cta",
        title: "Signup CTA",
        body: ".signup-cta button",
        body_text: "Sign Up",
      },
      {
        href: "/molecules/multi-select",
        title: "Multi select",
        body: ".d-multi-select-trigger__selection-label",
        body_text: "foo",
      },
      {
        href: "/molecules/sheets",
        title: "Sheets",
        body: ".styleguide-example__body button",
        body_text: "Open bottom sheet",
      },
      {
        href: "/molecules/toasts",
        title: "Toasts",
        body: ".styleguide__component-actions button",
        body_text: "Show default toast",
      },
      {
        href: "/molecules/dialog",
        title: "Dialog",
        body: ".styleguide__component-actions button",
        body_text: "Trigger",
      },
      {
        href: "/molecules/drag-and-drop",
        title: "Drag and drop",
        body: ".styleguide-drag-and-drop__swatches",
      },
      {
        href: "/molecules/tooltips",
        title: "Tooltips",
        body: ".fk-d-tooltip__label",
        body_text: "What is this?",
      },
      {
        href: "/molecules/topic-list-item",
        title: "Topic List Item",
        body: ".topic-list-item .raw-topic-link",
        body_text: "Example Topic Title 2000001",
      },
      {
        href: "/molecules/topic-notifications",
        title: "Topic Notifications",
        body: ".topic-notifications-tracking",
        body_text: "Normal",
      },
      {
        href: "/molecules/topic-timer-info",
        title: "Topic Timers",
        body: ".topic-timer-info .topic-timer-heading",
      },
      {
        href: "/molecules/virtual-list",
        title: "Virtual list",
        body: ".styleguide-virtual-list__row",
      },
      {
        href: "/molecules/tabs",
        title: "Tabs",
        body: ".d-tabs [role='tab']",
        body_text: "Overview",
      },
      {
        href: "/molecules/overflow-controls",
        title: "Overflow controls",
        body: ".styleguide-overflow-controls__chip",
        body_text: "Overview",
      },
    ],
    "organisms" => [
      { href: "/organisms/post", title: "Post", body: "article.boxed .cooked" },
      {
        href: "/organisms/post-list",
        title: "Post List",
        body: ".styleguide-post-list-item .post-list-item__details",
      },
      {
        href: "/organisms/post-oneboxes",
        title: "Post Oneboxes",
        body: "aside.onebox.githubpullrequest",
      },
      { href: "/organisms/topic-map", title: "Topic Map", body: ".topic-map__views-trigger" },
      {
        href: "/organisms/topic-footer-buttons",
        title: "Topic Footer Buttons",
        body: "#topic-footer-button-share-and-invite",
      },
      { href: "/organisms/topic-list", title: "Topic List", body: "th.topic-list-data.posters" },
      {
        href: "/organisms/basic-topic-list",
        title: "Basic Topic List",
        body: ".topic-list-body .raw-topic-link",
        body_text: "Example Topic Title 2000001",
      },
      {
        href: "/organisms/categories-list",
        title: "Categories List",
        body: ".category-list a.category-title-link",
      },
      { href: "/organisms/chat", title: "Chat", body: "textarea.chat-composer__input" },
      {
        href: "/organisms/docked-composer",
        title: "Docked Composer",
        body: ".docked-composer button.docked-composer__submit-btn",
      },
      { href: "/organisms/forms", title: "Forms", body: "form.form-kit #control-username" },
      {
        href: "/organisms/modal",
        title: "Modal",
        body: ".styleguide__component-sample button",
        body_text: "Open modal",
      },
      {
        href: "/organisms/navigation",
        title: "Navigation",
        body: ".navigation-container .category-breadcrumb",
      },
      {
        href: "/organisms/site-header",
        title: "Site Header",
        body: "header.d-header a.topic-link",
        body_text: "Example Topic Title 2000001",
      },
      {
        href: "/organisms/more-topics",
        title: "More Topics",
        body: ".more-topics__list .raw-topic-link",
        body_text: "Suggested Topic 1",
      },
    ],
  }

  before do
    SiteSetting.styleguide_enabled = true
    sign_in(admin)
  end

  # One tour of the select page. It confirms each group renders with working selects, and sets
  # the screenshot markers; behaviour is covered by the QUnit suites.
  it "tours the select examples" do
    visit "/styleguide/molecules/select?group=start"
    expect(styleguide).to have_heading("Select")
    screenshot_marker(label: "styleguide-select")
    status = PageObjects::Components::UiKit::DSelect.by_identifier("sg-default")
    status.select("draft")
    expect(status).to have_label("Draft")
    screenshot_marker(label: "styleguide-select-open", only: :desktop)
    input = status.search_field
    selected_length = -> { page.evaluate_script(<<~JS, input) }
      arguments[0].selectionEnd - arguments[0].selectionStart
    JS

    find(".styleguide-contents .d-page-header__title").click # blur to a resting, filled field
    input.click
    expect(status).to be_open
    expect(selected_length.call).to eq("Draft".length)

    find("[data-test-styleguide-subnav-link='data']").click
    expect(page).to have_current_path("/styleguide/molecules/select?group=data")
    large_list = PageObjects::Components::UiKit::DSelect.by_identifier("sg-large-list")
    large_list.open
    expect(large_list).to have_option("1")
    screenshot_marker(label: "styleguide-select-large-window", only: :desktop)
    large_list.close
    error = PageObjects::Components::UiKit::DSelect.by_identifier("sg-error")
    error.open_trigger
    using_wait_time(5) { expect(error).to have_message(:error) }
    screenshot_marker(label: "styleguide-select-error", only: :desktop)

    find("[data-test-styleguide-subnav-link='content']").click
    expect(page).to have_current_path("/styleguide/molecules/select?group=content")
    screenshot_marker(label: "styleguide-select-selection-resting", only: :desktop)
    grouped = PageObjects::Components::UiKit::DSelect.by_identifier("sg-grouped")
    grouped.open
    expect(grouped).to have_option("mont-blanc")
    expect(grouped.group_headers.size).to be >= 2
    screenshot_marker(label: "styleguide-select-grouped", only: :desktop)
    grouped.close

    find("[data-test-styleguide-subnav-link='selection']").click
    expect(page).to have_current_path("/styleguide/molecules/select?group=selection")
    maximum = PageObjects::Components::UiKit::DSelect.by_identifier("sg-maximum")
    maximum.open
    expect(maximum).to have_disabled_option("2")
    screenshot_marker(label: "styleguide-select-maximum", only: :desktop)
    maximum.close

    find("[data-test-styleguide-subnav-link='appearance']").click
    expect(page).to have_current_path("/styleguide/molecules/select?group=appearance")
    icon_only = PageObjects::Components::UiKit::DSelect.by_identifier("sg-icon-only")
    icon_only.open_trigger
    screenshot_marker(label: "styleguide-select-icon-only", only: :desktop)
    icon_only.select("right")
    expect(page).to have_css(".select-examples__aligned[data-alignment='right']")

    find("[data-test-styleguide-subnav-link='showcases']").click
    expect(page).to have_current_path("/styleguide/molecules/select?group=showcases")
    screenshot_marker(label: "styleguide-select-pickers", only: :desktop)
    colors = PageObjects::Components::UiKit::DSelect.by_identifier("sg-frame-colors")
    colors.open_trigger
    expect(colors).to have_listbox
    screenshot_marker(label: "styleguide-select-colors", only: :desktop)
  end

  # this test will check if the index page is rendering correctly and also ensures that all component pages are
  # declared in the sections hash above
  it "renders the index page correctly and collect information about the available page" do
    visit "/styleguide"
    expect(styleguide).to have_heading("Styleguide")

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
        existing_item = existing_items.find { |i| i[:title] == item[:title] }

        expect(existing_item).not_to be_nil,
        "Item #{item[:title]} not declared in section #{section}"
        expect(existing_item[:href]).to end_with(item[:href])

        expect(existing_items.size).to eq(items.size),
        "Section #{section} has a different number of items declared then what was found in the index page"
      end
    end
  end

  it "shows the not found page for a section that does not exist" do
    visit "/styleguide/molecules/does-not-exist"

    expect(page).to have_css(".page-not-found")
    expect(styleguide).to have_no_heading("Styleguide")
  end

  it "shows the UI kit source for each sheet preset" do
    visit "/styleguide/molecules/sheets"

    { bottom: "d-bottom-sheet", card: "d-card", stacks: "d-stack" }.each do |example, component|
      title = I18n.t("js.styleguide.sections.sheets.#{example}")
      styleguide.toggle_example_source(title)
      expect(styleguide).to have_example_source(title, text: "discourse/ui-kit/#{component}")
    end
  end

  it "lets users open a nested sheet and return to the first sheet in Arabic" do
    SiteSetting.default_locale = "ar"
    visit "/styleguide/molecules/sheets"

    styleguide.click_sheet_action(:open_stack)
    expect(styleguide).to have_focused_stack_level(1)

    styleguide.click_sheet_action(:open_nested)
    expect(styleguide).to have_focused_stack_level(2)

    styleguide.click_sheet_action(:close_nested)
    expect(styleguide).to have_focused_stack_level(1)
  end

  it "renders the drag and drop examples across all groups" do
    visit "/styleguide/molecules/drag-and-drop"

    expect(styleguide).to have_heading("Drag and drop")
    # The first group renders by default; the rest are behind the group subnav.
    expect(page).to have_css("[data-test-styleguide-group='basics']")
    expect(page).to have_css(".styleguide-drag-and-drop__zone")
    screenshot_marker(label: "styleguide-drag-and-drop")

    # Asserting on each group's own markup, not just its wrapper: the wrapper
    # renders before a broken example inside it throws, so a wrapper-only check
    # passes for a group whose examples never mounted.
    visit "/styleguide/molecules/drag-and-drop?group=basics"
    expect(page).to have_current_path("/styleguide/molecules/drag-and-drop?group=basics")
    expect(page).to have_css("[data-test-styleguide-group='basics']")
    expect(page).to have_css(".styleguide-drag-and-drop__swatches")

    {
      "sources" => ".styleguide-drag-and-drop__grip",
      "targets" => ".styleguide-drag-and-drop__zone.--inner",
      "outside" => ".styleguide-drag-and-drop__zone",
      "gestures" => ".styleguide-drag-and-drop__knob",
    }.each do |group, selector|
      find("[data-test-styleguide-subnav-link='#{group}']").click
      expect(page).to have_current_path("/styleguide/molecules/drag-and-drop?group=#{group}")
      expect(page).to have_css("[data-test-styleguide-group='#{group}']")
      expect(page).to have_css(selector)
    end

    visit "/styleguide/molecules/drag-and-drop?group=reacting"
    expect(page).to have_current_path("/styleguide/molecules/drag-and-drop?group=reacting")
    expect(page).to have_css("[data-test-styleguide-group='reacting']")
    expect(page).to have_css(".styleguide-drag-and-drop__panel")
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

    visit "/styleguide/molecules/drag-and-drop?group=resize"
    expect(page).to have_current_path("/styleguide/molecules/drag-and-drop?group=resize")
    expect(page).to have_css("[data-test-styleguide-group='resize']")
    expect(page).to have_css(".styleguide-drag-and-drop__resizable")
    # The separator and the handles are components; the raw edge is a modifier.
    expect(page).to have_css(".styleguide-example__kind", count: 3)
  end

  it "renders the breadcrumbs, tabs, overflow controls, and overflowing navigation bar examples" do
    visit "/styleguide/atoms/buttons"

    expect(styleguide).to have_breadcrumb("Styleguide")
    expect(styleguide).to have_breadcrumb("Buttons")

    visit "/styleguide/molecules/tabs"
    expect(styleguide).to have_heading("Tabs")
    expect(page).to have_css(".d-tabs [role='tablist']", count: 4)
    expect(page).to have_css(".d-tabs [role='tab'][aria-selected='true']", count: 4)
    expect(page).to have_css(".styleguide-tabs.--vertical [aria-orientation='vertical']")
    expect(page).to have_css(".styleguide-tabs.--narrow .d-overflow-controls__btn.--right")
    screenshot_marker(label: "styleguide-tabs")

    visit "/styleguide/molecules/overflow-controls"
    expect(styleguide).to have_heading("Overflow controls")
    expect(page).to have_css(".d-overflow-controls", count: 4)
    expect(page).to have_css(".d-overflow-controls__btn.--right", minimum: 3)
    expect(page).to have_css(".d-overflow-controls__btn.--down")
    expect(page).to have_css(".d-overflow-controls.--owned-scroller ul[data-d-scroll-overflow]")
    screenshot_marker(label: "styleguide-overflow-controls")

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

    expect(styleguide).to have_heading("Styleguide")
    # There is nothing to switch to, so the selector hides itself rather than offering a no-op.
    expect(styleguide).to have_no_color_selector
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
    it "renders #{section} sections" do
      items.each_with_index do |item, index|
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
        expect(styleguide).to have_heading(item[:title])
        expect(styleguide).to have_section_body(item[:body], text: item[:body_text])
        expect_no_render_errors_since(log_offset, section: item[:href])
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
      expect(styleguide).to have_heading("Font System")
      expect(page).to have_css("code.hljs")
    end
  end

  context "when the styleguide is only enabled for staff" do
    before { SiteSetting.styleguide_allowed_groups = Group::AUTO_GROUPS[:staff] }

    it "denies access to regular users" do
      user = Fabricate(:user)
      sign_in(user)
      visit "/styleguide"
      expect(page).to have_content("That page doesn’t exist or is private.")
    end

    it "allows access to staff users" do
      moderator = Fabricate(:moderator)
      sign_in(moderator)
      visit "/styleguide"
      expect(styleguide).to have_heading("Styleguide")
    end
  end
end
