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

  def group_names(heading)
    expect(page).to have_css(".sidebar-section[data-section-name='admin-#{heading}'] a")
    page
      .all(".sidebar-section[data-section-name='admin-#{heading}'] .sidebar-section-header-link")
      .map { |link| link["data-link-name"] }
  end

  def group_link(id) = "[data-link-name='admin_ia_section_#{id}']"

  def toggle_group(id)
    find("[data-section-name$='/admin-#{id}'] .sidebar-section-header-toggle").click
  end

  def active_link(name) = ".sidebar-section-link[data-link-name='#{name}'].active"

  before do
    SiteSetting.navigation_menu = "sidebar"

    sign_in(admin)
  end

  it "switches between forum and admin sidebars, opens and closes groups, and highlights active links" do
    Discourse.plugins_by_name["discourse-workflows"]&.stubs(enabled?: false)

    {
      "themes" => "themes/themes",
      "components" => "components/components",
      "theme-site-settings" => "themes/theme-site-settings",
    }.each do |page_name, path|
      visit("/admin/config/customize/#{page_name}")
      expect(page).to have_current_path("/admin/features/#{path}")
      expect(page).to have_css(active_link("admin_ia_feature_#{path[%r{[^/]+}]}"))
    end

    visit("/admin/all-settings")
    expect(page).to have_css(active_link("admin_ia_feature_all-settings"))

    visit("/")
    expect(sidebar).to have_add_section_button

    visit("/latest")
    expect(sidebar).to have_section("categories")
    sidebar.click_link_in_section("community", "admin")
    expect(page).to have_current_path("/admin")
    expect(sidebar).to be_visible
    expect(sidebar).to have_no_section("categories")
    expect(page).to have_no_css(".admin-main-nav")
    expect(sidebar).to have_no_add_section_button

    sidebar.click_back_to_forum
    expect(page).to have_current_path("/latest")
    expect(sidebar).to have_no_section("admin-root")

    visit("/hot")
    sidebar.click_link_in_section("community", "admin")
    expect(page).to have_current_path("/admin")
    sidebar.click_back_to_forum
    expect(page).to have_current_path("/hot")

    visit("/admin")
    expect(sidebar).to have_panel_header

    expect(link_names("root")).to eq(%w[admin_ia_home])
    expect(link_names("favorites")).to eq(
      %w[
        admin_ia_favorite_/admin/features/dashboard/highlights
        admin_ia_favorite_/admin/features/review/queue
      ],
    )
    expect(group_names("customize")).to eq(
      %w[
        admin_ia_section_site
        admin_ia_section_appearance
        admin_ia_section_community
        admin_ia_section_login-and-authentication
        admin_ia_section_members
      ],
    )
    expect(group_names("manage")).to include(
      "admin_ia_section_analytics",
      "admin_ia_section_moderation",
      "admin_ia_section_developers",
      "admin_ia_section_advanced",
    )
    expect(page).to have_no_css(
      ".sidebar-section[data-section-name='admin-customize'] .sidebar-section-link-prefix",
    )
    expect(page).to have_no_css(".sidebar-toggle-all-sections")

    toggle_group("site")
    expect(page).to have_current_path("/admin")
    find(".sidebar-section-link[data-link-name='admin_ia_feature_localization']").click
    expect(page).to have_css(active_link("admin_ia_feature_localization"))

    find(group_link("community")).click
    expect(page).to have_current_path("/admin/features/community")
    expect(page).to have_css("#{group_link("community")}.active")
    expect(sidebar).to have_section_collapsed("admin-customize/admin-community")
    expect(sidebar).to have_section_expanded("admin-customize/admin-site")

    find(".admin-feature-card[data-feature-id='categories'] .admin-feature-card__link").click
    expect(sidebar).to have_section_expanded("admin-customize/admin-community")
    expect(sidebar).to have_section_collapsed("admin-customize/admin-site")

    find("a[data-link-name='admin_ia_favorite_/admin/features/dashboard/highlights']").click
    expect(sidebar).to have_section_collapsed("admin-customize/admin-community")
    expect(sidebar).to have_section_collapsed("admin-manage/admin-analytics")
  end

  context "with subfolder" do
    before { set_subfolder "/discuss" }

    it "navigates back to homepage correctly" do
      visit("/discuss/admin")

      sidebar.click_back_to_forum
      expect(page).to have_current_path("/discuss/")
    end
  end

  context "when on mobile" do
    it "opens a group's links without leaving the menu", mobile: true do
      visit("/admin")
      sidebar_dropdown.click
      toggle_group("appearance")
      find(".sidebar-section-link[data-link-name='admin_ia_feature_logo']").click
      expect(page).to have_current_path(%r{\A/admin/features/logo})
      expect(page).to have_no_css(".sidebar-section-link")
    end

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
