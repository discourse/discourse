# frozen_string_literal: true

describe "Admin Reports" do
  fab!(:current_user, :admin)

  let(:reports_page) { PageObjects::Pages::AdminReport.new }
  let(:engagement_group) { I18n.t("admin_js.admin.reports.group_engagement") }
  let(:traffic_group) { I18n.t("admin_js.admin.reports.group_traffic") }

  before { sign_in(current_user) }

  context "when use_legacy_pageviews is true" do
    before { SiteSetting.use_legacy_pageviews = true }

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

  it "groups reports under headings, hides legacy reports from the index, and warns on direct access" do
    visit "/admin/reports"

    within(".admin-reports-group", text: engagement_group) do
      expect(page).to have_css(
        ".admin-section-landing-item__title",
        text: I18n.t("reports.signups.title"),
      )
    end
    expect(page).to have_css(".admin-reports-group__title", text: traffic_group)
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

  it "lets admins filter report groups from URLs and controls" do
    reports_page.visit_index(group: "engagement")

    expect(reports_page).to have_current_reports_path(group: "engagement")
    expect(reports_page.filter_controls).to have_dropdown_value(engagement_group)
    expect(reports_page).to have_group(engagement_group)
    expect(reports_page).to have_no_group(traffic_group)

    reports_page.filter_controls.select_dropdown_option(traffic_group)

    expect(reports_page).to have_current_reports_path(group: "traffic")
    expect(reports_page.filter_controls).to have_dropdown_value(traffic_group)
    expect(reports_page).to have_group(traffic_group)
    expect(reports_page).to have_no_group(engagement_group)

    reports_page.filter_controls.select_all_dropdown_option

    expect(reports_page).to have_current_all_reports_path
    expect(reports_page.filter_controls).to have_dropdown_value(
      I18n.t("admin_js.admin.reports.all_groups"),
    )
    expect(reports_page).to have_group(engagement_group)
    expect(reports_page).to have_group(traffic_group)
  end
end
