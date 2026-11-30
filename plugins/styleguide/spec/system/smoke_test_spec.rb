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
      { href: "/atoms/forms", title: "Forms", body: "form.form-kit #control-username" },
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
        href: "/molecules/select-comparison",
        title: "Select comparison",
        body: ".styleguide-select-comparison__new .d-select",
      },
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
        body: "button.topic-notifications-tracking",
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
        body: ".styleguide-virtual-list__row[role='option']",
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

  it "lets the user view the select examples" do
    visit "/styleguide/molecules/select?group=start"

    expect(styleguide).to have_heading("Select")
    screenshot_marker(label: "styleguide-select")

    select = PageObjects::Components::UiKit::DSelect.by_identifier("sg-default")
    select.open
    expect(page).to have_text("Draft")
    screenshot_marker(label: "styleguide-select-open", only: :desktop)
  end

  it "shows the large virtualized list at the top and scrolled deep into the list" do
    visit "/styleguide/molecules/select?group=limits"
    expect(styleguide).to have_heading("Select")

    large_list = PageObjects::Components::UiKit::DSelect.by_identifier("sg-large-list")
    large_list.open
    expect(page).to have_css(large_list.option_selector)
    screenshot_marker(label: "styleguide-select-large-window", only: :desktop)

    large_list.reveal_to_index(999)
    screenshot_marker(label: "styleguide-select-large-deep", only: :desktop)
  end

  it "shows options grouped under section headers" do
    visit "/styleguide/molecules/select?group=content"
    expect(styleguide).to have_heading("Select")

    grouped = PageObjects::Components::UiKit::DSelect.by_identifier("sg-grouped")
    grouped.open
    expect(page).to have_css(grouped.in_panel(".d-select__group-header"), minimum: 2)
    screenshot_marker(label: "styleguide-select-grouped", only: :desktop)
  end

  it "shows a pinned footer below the option list" do
    visit "/styleguide/molecules/select?group=content"
    expect(styleguide).to have_heading("Select")

    footer = PageObjects::Components::UiKit::DSelect.by_identifier("sg-footer")
    footer.open
    expect(page).to have_css(footer.in_panel(".d-select__panel > .d-select__footer"))
    screenshot_marker(label: "styleguide-select-footer", only: :desktop)
  end

  it "shows the picker gallery and a category row with its badge, count and lock" do
    visit "/styleguide/molecules/select?group=showcases"
    expect(styleguide).to have_heading("Select")
    screenshot_marker(label: "styleguide-select-pickers", only: :desktop)

    # The category row is the page's most visible custom row and the one shaped to match core's
    # own: the badge carries the topic count and the restricted lock, with the description on a
    # second line.
    categories = PageObjects::Components::UiKit::DSelect.by_identifier("sg-categories")
    categories.open_trigger
    expect(page).to have_css(categories.in_panel(".select-showcases__category-status .topic-count"))
    expect(page).to have_css(categories.in_panel(".select-showcases__category-desc"))
    screenshot_marker(label: "styleguide-select-category", only: :desktop)
  end

  it "lets the user compare the color palettes" do
    visit "/styleguide/molecules/select?group=showcases"
    colors = PageObjects::Components::UiKit::DSelect.by_identifier("sg-colors")

    colors.open_trigger

    expect(colors).to have_listbox
    screenshot_marker(label: "styleguide-select-colors", only: :desktop)
  end

  it "shows the muted source-error state" do
    visit "/styleguide/molecules/select?group=states"
    expect(styleguide).to have_heading("Select")

    # A button-variant trigger has no inline input, so open it directly rather than via the
    # typeahead-oriented page object.
    combobox = PageObjects::Components::UiKit::DSelect.by_identifier("sg-error")
    combobox.open_trigger
    expect(page).to have_css(
      combobox.in_panel(".d-select__error .d-icon-triangle-exclamation"),
      wait: 5,
    )
    screenshot_marker(label: "styleguide-select-error", only: :desktop)
  end

  it "shows disabled options and a limit message at the selection maximum" do
    visit "/styleguide/molecules/select?group=selection"
    expect(styleguide).to have_heading("Select")

    maximum = PageObjects::Components::UiKit::DSelect.by_identifier("sg-maximum")
    maximum.open
    expect(page).to have_css(maximum.in_panel(".d-select__panel .d-select__limit"))
    expect(page).to have_css(maximum.in_panel("[role='option'][aria-disabled='true']"))
    screenshot_marker(label: "styleguide-select-maximum", only: :desktop)
  end

  it "shows a first-class none row in the single-select list" do
    visit "/styleguide/molecules/select?group=selection"
    expect(styleguide).to have_heading("Select")

    none = PageObjects::Components::UiKit::DSelect.by_identifier("sg-none")
    none.open
    # The listbox renders in a portal, not inside the example wrapper.
    expect(page).to have_css(none.in_panel("[role='option'].--none"))
    screenshot_marker(label: "styleguide-select-none", only: :desktop)
  end

  it "shows an icon-only toolbar trigger whose glyph and sample follow the selection" do
    visit "/styleguide/molecules/select?group=appearance"
    expect(styleguide).to have_heading("Select")

    expect(page).to have_css(
      "[data-identifier='sg-icon-only'][data-trigger].--icon-only .d-select__leading-icon",
    )
    page.scroll_to(find("[data-identifier='sg-icon-only'][data-trigger]"), align: :center)
    # Open it: the dropdown must size to its own options, not the compact trigger, so labels
    # are not clipped.
    icon_only = PageObjects::Components::UiKit::DSelect.by_identifier("sg-icon-only")
    icon_only.open_trigger
    expect(page).to have_css(icon_only.option_selector, text: "Align right")
    screenshot_marker(label: "styleguide-select-icon-only", only: :desktop)

    icon_only.select_value("right")
    expect(page).to have_css(".select-examples__aligned[data-alignment='right']")
    expect(page).to have_css("[data-identifier='sg-icon-only'][data-trigger] .d-icon-align-right")
  end

  it "shows a custom selection that becomes an editable label on open" do
    visit "/styleguide/molecules/select?group=content"
    expect(styleguide).to have_heading("Select")

    # Resting: the :selection block renders the compact avatar + name summary.
    expect(page).to have_css(
      "[data-identifier='sg-selection'][data-trigger] .d-select__presentation .select-examples__avatar",
    )
    page.scroll_to(find("[data-identifier='sg-selection'][data-trigger]"), align: :center)
    screenshot_marker(label: "styleguide-select-selection-resting", only: :desktop)

    # Open: the custom markup gives way to the plain editable label in the filter input.
    selection = PageObjects::Components::UiKit::DSelect.by_identifier("sg-selection")
    selection.open_trigger
    expect(page).to have_css(selection.option_selector, text: "Maya Alvarez")
    expect(page).to have_no_css(
      "[data-identifier='sg-selection'][data-trigger] .d-select__presentation",
    )
    screenshot_marker(label: "styleguide-select-selection-open", only: :desktop)
  end

  it "places the caret in the typeahead on click instead of selecting the whole value" do
    visit "/styleguide/molecules/select?group=start"
    expect(styleguide).to have_heading("Select")

    # The first example is the default typeahead: the chosen label renders inside the input.
    typeahead = first(".select-examples__control")
    typeahead.find(".d-select__input").click
    find("[role='option']", text: "Draft").click
    expect(typeahead).to have_field(with: "Draft")

    label_fully_selected = lambda { page.evaluate_script(<<~JS) }
          (() => {
            const input = document.querySelector(
              ".select-examples__control .d-select__input"
            );
            return (
              document.activeElement === input &&
              input.value.length > 0 &&
              input.selectionStart === 0 &&
              input.selectionEnd === input.value.length
            );
          })()
        JS

    # Clicking directly on the label text must place the caret there, not select the whole
    # value (the reported bug: a click ends up highlighting the entire label).
    find(".styleguide-contents .d-page-header__title").click # blur to a resting, filled field
    typeahead.find(".d-select__input").click
    expect(page).to have_css("[role='listbox']")
    expect(label_fully_selected.call).to eq(false)

    # Clicking the chevron opens via a programmatic focus; it must not select-all either.
    find(".styleguide-contents .d-page-header__title").click
    typeahead.find(".d-select__caret").click
    expect(page).to have_css("[role='listbox']")
    expect(label_fully_selected.call).to eq(false)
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

  it "shows the reader the trail back to the styleguide index" do
    visit "/styleguide/atoms/buttons"

    expect(styleguide).to have_breadcrumb("Styleguide")
    expect(styleguide).to have_breadcrumb("Buttons")
  end

  it "renders the drag and drop examples" do
    visit "/styleguide/molecules/drag-and-drop"

    expect(styleguide).to have_heading("Drag and drop")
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

    expect(styleguide).to have_heading("Tabs")
    expect(page).to have_css(".d-tabs [role='tablist']", count: 4)
    expect(page).to have_css(".d-tabs [role='tab'][aria-selected='true']", count: 4)
    expect(page).to have_css(".styleguide-tabs.--vertical [aria-orientation='vertical']")
    expect(page).to have_css(".styleguide-tabs.--narrow .d-overflow-controls__btn.--right")
    screenshot_marker(label: "styleguide-tabs")
  end

  it "renders the overflow controls examples" do
    visit "/styleguide/molecules/overflow-controls"

    expect(styleguide).to have_heading("Overflow controls")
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

    expect(styleguide).to have_heading("Styleguide")
    # There is nothing to switch to, so the selector hides itself rather than offering a no-op.
    expect(styleguide).to have_no_color_selector
  end

  def expect_no_render_errors_since(log_offset, section:)
    errors =
      $playwright_logger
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
      titles = items_in_tour.pluck(:title).join(", ")
      it "renders #{section} sections: #{titles}" do
        items_in_tour.each_with_index do |item, index|
          path = "/styleguide#{item[:href]}"
          log_offset = $playwright_logger.logs.size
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
