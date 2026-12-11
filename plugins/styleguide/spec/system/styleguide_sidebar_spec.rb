# frozen_string_literal: true

RSpec.describe "Styleguide sidebar panel" do
  include ThemeScreenshotMarker

  fab!(:admin)

  let(:styleguide) { PageObjects::Pages::Styleguide.new }
  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }
  let(:sidebar_dropdown) { PageObjects::Components::SidebarHeaderDropdown.new }
  let(:filter) { PageObjects::Components::Filter.new }

  before do
    SiteSetting.styleguide_enabled = true
    SiteSetting.navigation_menu = "sidebar"
    sign_in(admin)
  end

  it "shows the styleguide panel and active section, then restores the forum sidebar on exit" do
    visit "/styleguide/atoms/buttons"

    expect(sidebar).to be_visible
    expect(page).to have_css(".sidebar-sections.styleguide-panel")

    %w[syntax atoms molecules organisms].each do |category|
      expect(sidebar).to have_section("styleguide-category-#{category}")
    end

    # The forum's own sections are displaced rather than merely pushed down.
    expect(sidebar).to have_no_section("categories")

    expect(styleguide).to have_active_nav_link(I18n.t("js.styleguide.sections.buttons.title"))
    screenshot_marker(label: "styleguide-sidebar", only: :desktop)

    sidebar.click_back_to_forum

    expect(sidebar).to have_section("categories")
    expect(page).to have_no_css(".sidebar-sections.styleguide-panel")
  end

  # The styleguide's nav used to render unconditionally, so a reader who prefers the header
  # dropdown must not lose it now that it lives in the sidebar.
  it "renders for a reader whose navigation menu preference is the header dropdown" do
    SiteSetting.navigation_menu = NavigationMenuSiteSetting::HEADER_DROPDOWN

    visit "/styleguide/atoms/buttons"

    expect(page).to have_css(".sidebar-sections.styleguide-panel")
  end

  # Mobile never renders the fixed sidebar, so the panel reaches the reader through the header
  # dropdown instead. That is a separate path from the desktop one and needs its own coverage.
  it "reaches the styleguide navigation through the header dropdown on mobile", mobile: true do
    visit "/styleguide"

    sidebar_dropdown.click

    expect(page).to have_css(".sidebar-sections.styleguide-panel")
    expect(sidebar).to have_section("styleguide-category-atoms")
    expect(sidebar).to have_no_section("categories")

    sidebar.click_link_in_section("styleguide-category-atoms", "styleguide-section-buttons")

    expect(page).to have_current_path("/styleguide/atoms/buttons")
    expect(sidebar_dropdown).to be_hidden
  end

  it "lists and filters section links on the index without a panel switch button" do
    visit "/styleguide"

    buttons = I18n.t("js.styleguide.sections.buttons.title")
    typography = I18n.t("js.styleguide.sections.typography.title")
    expect(sidebar).to have_section_link(buttons, href: "/styleguide/atoms/buttons")
    expect(sidebar).to have_no_switch_button("styleguide")

    filter.filter(typography.downcase)

    expect(sidebar).to have_section_link(typography)
    expect(sidebar).to have_no_section_link(buttons)
  end
end
