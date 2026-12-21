# frozen_string_literal: true

describe "Admin Reports" do
  fab!(:current_user, :admin)

  let(:reports_page) { PageObjects::Pages::AdminReport.new }

  before { sign_in(current_user) }

  context "when use_legacy_pageviews is true" do
    before { SiteSetting.use_legacy_pageviews = true }

    # parity: reports.show.legacy-pageviews-redirect
    it "redirects from site_traffic to consolidated_page_views" do
      visit "/admin/reports/site_traffic"
      expect(page).to have_current_path("/admin/reports/consolidated_page_views")
    end
  end

  context "when use_legacy_pageviews is false" do
    before { SiteSetting.use_legacy_pageviews = false }

    it "does not redirect site_traffic to consolidated_page_views" do
      visit "/admin/reports/site_traffic"
      expect(page).to have_current_path("/admin/reports/site_traffic")
    end
  end

  # parity: reports.list.happy-path
  it "groups reports under headings, hides legacy reports from the index, and warns on direct access" do
    visit "/admin/reports"

    within(".admin-reports-group", text: "Engagement") do
      expect(page).to have_css(
        ".admin-section-landing-item__title",
        text: I18n.t("reports.signups.title"),
      )
    end
    expect(page).to have_css(".admin-reports-group__title", text: "Traffic")
    expect(page).to have_no_css(
      ".admin-section-landing-item__title",
      text: I18n.t("reports.bookmarks.title"),
    )

    visit "/admin/reports/bookmarks"

    expect(page).to have_css(".admin-report")
    expect(page).to have_css(
      ".alert.alert-info",
      text: I18n.t("admin_js.admin.reports.legacy_warning"),
    )
  end

  # parity: reports.show.category-filter
  it "lets admins pick multiple categories to filter a report" do
    category_1 = Fabricate(:category)
    category_2 = Fabricate(:category)

    reports_page.visit_report("activity_by_category")

    expect(reports_page).to have_rendered_report("activity_by_category")
    expect(reports_page).to have_category_filter

    filter = reports_page.category_filter
    filter.expand
    filter.select_row_by_value(category_1.id)
    filter.select_row_by_value(category_2.id)

    expect(reports_page).to have_selected_category(category_1)
    expect(reports_page).to have_selected_category(category_2)
  end

  # parity: reports.show.group-filter
  it "lets admins filter report groups from URLs and controls" do
    reports_page.visit_index(group: "engagement")

    expect(reports_page).to have_current_reports_path(group: "engagement")
    expect(reports_page.filter_controls).to have_dropdown_value("Engagement")
    expect(reports_page).to have_group("Engagement")
    expect(reports_page).to have_no_group("Traffic")

    reports_page.filter_controls.select_dropdown_option("Traffic")

    expect(reports_page).to have_current_reports_path(group: "traffic")
    expect(reports_page.filter_controls).to have_dropdown_value("Traffic")
    expect(reports_page).to have_group("Traffic")
    expect(reports_page).to have_no_group("Engagement")

    reports_page.filter_controls.select_all_dropdown_option

    expect(reports_page).to have_current_all_reports_path
    expect(reports_page.filter_controls).to have_dropdown_value("All groups")
    expect(reports_page).to have_group("Engagement")
    expect(reports_page).to have_group("Traffic")
  end

  describe "in the Analytics › Reports tab" do
    before { SiteSetting.admin_new_navigation = true }

    it "tags reports with their group and filters the list by a tag" do
      reports_page.visit_index

      expect(page).to have_current_path("/admin/features/analytics/reports/reports")
      expect(reports_page.row("signups")).to have_css(
        ".admin-feature-reports__group",
        text: "Engagement",
      )

      reports_page.click_group_tag("signups")

      expect(page).to have_current_path(/group=engagement/)
      expect(reports_page).to have_listed_report(I18n.t("reports.signups.title"))
      expect(reports_page).to have_no_listed_report(I18n.t("reports.topics.title"))
    end

    it "adds a report to the dashboard from the list and removes it from the report" do
      add = I18n.t("admin_js.admin.reports.dashboard.add")
      remove = I18n.t("admin_js.admin.reports.dashboard.remove")

      reports_page.visit_index.click_dashboard_toggle("signups")

      expect(reports_page).to have_dashboard_toggle(remove, "signups")
      expect(AdminDashboardReport.exists?(source: "core_report", identifier: "signups")).to eq(true)

      reports_page.visit_report("signups")
      expect(reports_page).to have_dashboard_toggle(remove)
      reports_page.click_dashboard_toggle

      expect(reports_page).to have_dashboard_toggle(add)
      expect(AdminDashboardReport.exists?(source: "core_report", identifier: "signups")).to eq(
        false,
      )
    end
  end
end
