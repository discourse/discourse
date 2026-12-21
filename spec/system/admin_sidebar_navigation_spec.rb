# frozen_string_literal: true

describe "Admin | Sidebar Navigation" do
  fab!(:admin)
  fab!(:moderator)

  let(:sidebar) { PageObjects::Components::NavigationMenu::Sidebar.new }
  let(:sidebar_dropdown) { PageObjects::Components::SidebarHeaderDropdown.new }

  def link_names(section)
    expect(page).to have_css(".sidebar-section[data-section-name='admin-#{section}'] a")
    page
      .all(".sidebar-section[data-section-name='admin-#{section}'] .sidebar-section-link-wrapper")
      .map { |link| link["data-list-item-name"] }
  end

  def active_link(name) = ".sidebar-section-link[data-link-name='#{name}'].active"

  before do
    SiteSetting.navigation_menu = "sidebar"

    sign_in(admin)
  end

  it "shows the sidebar when navigating to an admin route and hides it when leaving" do
    visit("/latest")
    expect(sidebar).to have_section("categories")
    sidebar.click_link_in_section("community", "admin")
    expect(page).to have_current_path("/admin")
    expect(sidebar).to be_visible
    expect(sidebar).to have_no_section("categories")
    expect(page).to have_no_css(".admin-main-nav")

    sidebar.click_back_to_forum
    expect(page).to have_current_path("/latest")
    expect(sidebar).to have_no_section("admin-root")
  end

  it "goes back to exactly the same page when clicking back to forum" do
    visit("/hot")

    sidebar.click_link_in_section("community", "admin")

    sidebar.click_back_to_forum
    expect(page).to have_current_path("/hot")
  end

  context "with subfolder" do
    before { set_subfolder "/discuss" }

    it "navigates back to homepage correctly" do
      visit("/discuss/admin")

      sidebar.click_back_to_forum
      expect(page).to have_current_path("/discuss/")
    end
  end

  it "shows a panel header, the pinned links and the Features section, which can be collapsed" do
    visit("/admin")
    expect(sidebar).to have_panel_header

    expect(link_names("root")).to eq(%w[admin_ia_home admin_ia_dashboard])
    expect(link_names("favorites")).to eq(
      %w[
        admin_ia_favorite_/admin/features/review
        admin_ia_favorite_/admin/features/users
        admin_ia_favorite_/admin/features/groups
        admin_ia_favorite_/admin/features/categories
      ],
    )
    expect(link_names("community")).to eq(
      %w[
        admin_ia_section_appearance
        admin_ia_section_spaces
        admin_ia_section_members
        admin_ia_section_login-and-authentication
        admin_ia_section_writing
        admin_ia_feature_search
      ],
    )
    expect(link_names("management")).to include("admin_ia_section_moderation")
    expect(page).to have_no_css(
      ".sidebar-section[data-section-name='admin-community'] .sidebar-section-link-prefix",
    )
    expect(link_names("site")).to include("admin_ia_feature_about-your-site")
    expect(link_names("admin")).to include(
      "admin_ia_feature_security",
      "admin_ia_section_developers",
      "admin_ia_section_advanced",
    )
    expect(sidebar).to have_section_expanded("admin-community")

    sidebar.toggle_all_sections
    expect(sidebar).to have_section_collapsed("admin-community")

    sidebar.toggle_all_sections
    expect(sidebar).to have_section_expanded("admin-community")
  end

  context "when on mobile" do
    it "shows the admin sidebar links in the header-dropdown when navigating to an admin route and hides them when leaving",
       mobile: true do
      visit("/latest")
      sidebar_dropdown.click
      expect(sidebar).to have_section("community")
      sidebar.click_link_in_section("community", "admin")
      expect(page).to have_current_path("/admin")
      sidebar_dropdown.click
      expect(sidebar).to have_no_section("community")
      expect(page).to have_no_css(".admin-main-nav")

      sidebar.click_back_to_forum
      expect(page).to have_current_path("/latest")

      sidebar_dropdown.click
      expect(sidebar).to have_no_section("admin-root")
    end
  end

  it "highlights Appearance on Themes & components' pages" do
    %w[themes components theme-site-settings].each do |page_name|
      visit("/admin/config/customize/#{page_name}")

      expect(page).to have_current_path("/admin/features/themes-and-components/#{page_name}")
      expect(page).to have_css(active_link("admin_ia_section_appearance"))
    end
  end

  it "highlights Advanced on All settings" do
    visit("/admin/all-settings")
    expect(page).to have_css(active_link("admin_ia_section_advanced"))
  end

  it "does not show the button to customize sidebar sections, that is only supported in the main panel" do
    visit("/")
    expect(sidebar).to have_add_section_button
    visit("/admin")
    expect(sidebar).to have_no_add_section_button
  end

  it "displays limited links for moderator" do
    sign_in(moderator)
    visit("/admin")

    expect(link_names("root")).to eq(
      %w[admin_ia_home admin_ia_dashboard admin_review admin_ia_users],
    )
    expect(link_names("features")).to include(
      "admin_ia_feature_watched-words",
      "admin_ia_feature_logs-and-screening",
      "admin_ia_feature_groups",
      "admin_ia_feature_reports",
    )
    expect(link_names("features")).not_to include("admin_ia_section_appearance")
  end
end
