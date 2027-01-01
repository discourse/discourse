# frozen_string_literal: true

describe "Admin Dashboard Redesign" do
  fab!(:current_user, :admin)

  let(:dashboard) { PageObjects::Pages::AdminDashboard.new }
  let(:dashboard_reports) { PageObjects::Pages::AdminDashboardReports.new }
  let(:admin_report) { PageObjects::Pages::AdminReport.new }

  before { sign_in(current_user) }

  context "with progressive section loading" do
    let(:cdp) { PageObjects::CDP.new }

    before do
      AdminDashboardSectionConfiguration.update(
        [{ id: "highlights", visible: true }, { id: "traffic", visible: true }],
        actor: current_user,
      )
    end

    # parity: dashboard.sections.progressive
    it "shows highlights while traffic is still waiting for a response" do
      cdp.with_paused_request(%r{/admin/dashboard/sections/traffic\.json}) do |request|
        dashboard.visit_with_pending_requests
        request.wait
        expect(dashboard).to have_highlights_content
        expect(dashboard).to have_section_loading("traffic")
      end
      expect(dashboard).to have_no_section_loading("traffic")
      expect(dashboard).to have_no_section_error("traffic")
    end

    # parity: dashboard.sections.offscreen
    it "defers offscreen data until staff scroll to the section" do
      dashboard.visit
      expect(dashboard).to have_highlights_content
      expect(dashboard).to have_section_loading("search")
      dashboard.scroll_to_section("search")
      expect(dashboard).to have_no_section_loading("search")
      expect(dashboard).to have_no_section_error("search")
    end

    # parity: dashboard.sections.retry
    it "lets staff retry a failed section while other sections stay visible" do
      dashboard.fail_next_section_request("traffic").visit
      expect(dashboard).to have_section_error("traffic")
      expect(dashboard).to have_no_section_loading("traffic")
      expect(dashboard).to have_highlights_content
      dashboard.retry_section("traffic")
      expect(dashboard).to have_no_section_error("traffic")
      expect(dashboard).to have_no_section_loading("traffic")
      expect(dashboard).to have_highlights_content
    end
  end

  # parity: dashboard.user-use-preset-range-select
  it "allows a user to use a preset range or select a custom range",
     time: Time.utc(2026, 5, 26, 12, 0, 0) do
    dashboard.visit
    expect(dashboard).to have_active_period("last_30_days")

    dashboard.select_preset("last_7_days")

    expect(page).to have_current_path("/admin?range=last_7_days")
    expect(dashboard).to have_active_period("last_7_days")

    picker = dashboard.open_custom_date_range
    picker.pick_day("2026-05-01")
    picker.pick_day("2026-05-20")
    picker.apply

    expect(dashboard).to have_active_period("custom")
    expect(page).to have_current_path(
      "/admin?end_date=2026-05-20&range=custom&start_date=2026-05-01",
    )
    expect(dashboard).to have_custom_label("May 1, 2026 – May 20, 2026")

    dashboard.select_preset("last_6_months")

    expect(page).to have_current_path("/admin?range=last_6_months")
    expect(dashboard).to have_active_period("last_6_months")
  end

  # parity: dashboard.return-dashboard-after-viewing-report
  it "lets admins return to the dashboard after viewing a report" do
    admin_report.visit_default_dashboard_report

    expect(admin_report).to have_back_to_all_reports
    expect(admin_report).to have_no_back_to_dashboard

    admin_report.go_back

    expect(admin_report).to have_current_all_reports_path

    dashboard.visit_with_custom_range(from: "2026-01-01", to: "2026-01-31")
    expect(dashboard_reports).to have_default_report

    dashboard_reports.open_default_report

    expect(admin_report).to have_back_to_dashboard
    expect(admin_report).to have_no_back_to_all_reports

    admin_report.go_back

    expect(dashboard).to have_custom_range(from: "2026-01-01", to: "2026-01-31")
  end
end
