# frozen_string_literal: true

describe "Admin Dashboard Redesign | Site Traffic section" do
  fab!(:current_user, :admin)
  fab!(:moderator)

  let(:dashboard) { PageObjects::Pages::AdminDashboard.new }
  let(:date_range_picker) { PageObjects::Components::AdminDashboardDateRangePicker.new }

  def traffic_text(key, **)
    I18n.t("admin_js.admin.dashboard.site_traffic.#{key}", **).tr("\u00A0", " ")
  end

  def headline(period, count)
    traffic_text("headline.#{period}", count:, formatted_count: count.to_s)
  end

  def comparison(key, from, to, count: nil, from_year: false)
    start_format = from_year ? "long_with_year_no_time" : "long_no_year_no_time"
    traffic_text(
      "comparison_tooltip.#{key}",
      count:,
      start: date_range_picker.format_date(from, I18n.t("js.dates.#{start_format}")),
      end: date_range_picker.format_date(to, I18n.t("js.dates.long_with_year_no_time")),
    )
  end

  before do
    AdminDashboardSectionConfiguration.update(
      [
        { id: "traffic", visible: true },
        { id: "highlights", visible: false },
        { id: "reports", visible: false },
        { id: "engagement", visible: false },
      ],
      actor: current_user,
    )
    SiteSetting.use_legacy_pageviews = false
    SiteSetting.embed_topics_list = true
    sign_in(current_user)
  end

  it "lets staff review pageview totals, inspect tooltips, and compare another period",
     time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
    Fabricate(:embeddable_host)

    Fabricate(:logged_in_browser_application_request, date: "2025-11-18", count: 25)
    Fabricate(:logged_in_browser_application_request, date: "2026-03-16", count: 5)

    Fabricate(:logged_in_browser_application_request, date: "2026-05-01", count: 15)
    Fabricate(:logged_in_browser_application_request, date: "2026-05-12", count: 20)
    Fabricate(:anonymous_browser_application_request, date: "2026-05-12", count: 10)
    Fabricate(:crawler_application_request, date: "2026-05-12", count: 5)
    Fabricate(:embedded_application_request, date: "2026-05-12", count: 3)

    dashboard.visit
    expect(dashboard).to have_section("traffic")

    traffic = dashboard.site_traffic

    expect(traffic).to have_headline(headline("last_30_days", 45))
    expect(traffic).to have_up_trend(traffic_text("trend.up", percent: "800%"))
    expect(traffic).to have_metric(traffic_text("kpi.logged_in_share.label"), "78%")

    traffic.hover_comparison_tooltip
    expect(traffic).to have_comparison_tooltip(
      comparison("previous_30_days", "2026-03-16", "2026-04-14"),
    )

    traffic.hover_logged_in_share_tooltip
    expect(traffic).to have_logged_in_share_tooltip(traffic_text("kpi.logged_in_share.tooltip"))

    dashboard.select_preset("last_7_days")

    expect(traffic).to have_headline(headline("last_7_days", 30))
    expect(traffic).to have_trend(traffic_text("trend.up", percent: "100%"))

    traffic.hover_comparison_tooltip
    expect(traffic).to have_comparison_tooltip(
      comparison("previous_7_days", "2026-05-01", "2026-05-07"),
    )

    dashboard.select_preset("last_3_months")

    expect(traffic).to have_headline(headline("last_3_months", 50))
    expect(traffic).to have_trend(traffic_text("trend.up", percent: "100%"))

    traffic.hover_comparison_tooltip
    expect(traffic).to have_comparison_tooltip(
      comparison("previous_3_months", "2025-11-18", "2026-02-14", from_year: true),
    )
  end

  it "shows staff when pageviews are down compared with the previous period",
     time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
    Fabricate(:logged_in_browser_application_request, date: "2026-03-16", count: 80)

    Fabricate(:logged_in_browser_application_request, date: "2026-05-12", count: 20)

    dashboard.visit
    traffic = dashboard.site_traffic

    expect(traffic).to have_headline(headline("last_30_days", 20))
    expect(traffic).to have_down_trend(traffic_text("trend.down", percent: "75%"))
  end

  it "shows staff traffic for a selected custom date range",
     time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
    Fabricate(:logged_in_browser_application_request, date: "2026-04-28", count: 10)

    Fabricate(:logged_in_browser_application_request, date: "2026-05-01", count: 20)

    dashboard.visit_with_query(range: "custom", start_date: "2026-05-01", end_date: "2026-05-03")
    traffic = dashboard.site_traffic

    expect(traffic).to have_headline(headline("selected_period", 20))
    expect(traffic).to have_trend(traffic_text("trend.up", percent: "100%"))

    traffic.hover_comparison_tooltip
    expect(traffic).to have_comparison_tooltip(
      comparison("previous_days", "2026-04-28", "2026-04-30", count: 3),
    )
  end

  it "shows staff login-required pageviews without logged-in share",
     time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
    SiteSetting.login_required = true

    Fabricate(:embeddable_host)
    Fabricate(:logged_in_browser_application_request, date: "2026-05-12", count: 9)
    Fabricate(:anonymous_browser_application_request, date: "2026-05-12", count: 19)

    Fabricate(:crawler_application_request, date: "2026-05-12", count: 29)
    Fabricate(:embedded_application_request, date: "2026-05-12", count: 5)

    dashboard.visit
    traffic = dashboard.site_traffic

    expect(traffic).to have_headline(headline("last_30_days", 9))
    expect(traffic).to have_no_metric(traffic_text("kpi.logged_in_share.label"))
  end

  it "shows staff a zero-value traffic chart when no pageviews were recorded",
     time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
    ApplicationRequest.delete_all

    dashboard.visit
    traffic = dashboard.site_traffic

    expect(traffic).to have_headline(headline("last_30_days", 0))
    expect(traffic).to have_no_trend
    expect(traffic).to have_no_comparison_tooltip
    expect(traffic).to have_chart
  end

  it "takes an admin to the traffic explorer with the selected period when they click See details" do
    Fabricate(:logged_in_browser_application_request, date: "2026-05-05", count: 10)

    dashboard.visit_with_query(range: "custom", start_date: "2026-05-01", end_date: "2026-05-12")
    traffic = dashboard.site_traffic

    expect(traffic).to have_chart
    expect(traffic).to have_see_details_link

    traffic.click_see_details

    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?end_date=2026-05-12&range=custom&start_date=2026-05-01",
    )
  end

  it "keeps the aggregate traffic report available to admins when legacy pageviews are enabled" do
    SiteSetting.use_legacy_pageviews = true

    dashboard.visit_with_query(range: "custom", start_date: "2026-05-01", end_date: "2026-05-12")
    dashboard.site_traffic.click_see_details

    expect(page).to have_current_path(
      "/admin/reports/consolidated_page_views?end_date=2026-05-12&start_date=2026-05-01",
    )
  end

  it "keeps the aggregate traffic report available to moderators" do
    sign_in(moderator)

    dashboard.visit_with_query(range: "custom", start_date: "2026-05-01", end_date: "2026-05-12")
    dashboard.site_traffic.click_see_details

    expect(page).to have_current_path(
      "/admin/reports/site_traffic?end_date=2026-05-12&start_date=2026-05-01",
    )
  end

  context "with top countries, top referrers, and top entry URLs cards" do
    before do
      Discourse.stubs(:current_hostname).returns("test.localhost")
      Discourse.cache.clear
    end

    it "shows ranked top countries and top referrers when events exist in the period",
       time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
      2.times do
        Fabricate(
          :browser_pageview_event,
          country_code: "US",
          normalized_referrer: "news.ycombinator.com/item?id=42",
          created_at: "2026-05-12",
        )
      end
      Fabricate(
        :browser_pageview_event,
        country_code: "GB",
        normalized_referrer: "reddit.com/r/discourse",
        created_at: "2026-05-12",
      )
      Fabricate(
        :browser_pageview_event,
        country_code: "DE",
        normalized_referrer: nil,
        created_at: "2026-05-12",
      )
      # Internal-referrer and direct (no-referrer) pageviews must not dilute the
      # top referrers percent denominator (it counts external referrer traffic only).
      6.times do
        Fabricate(
          :browser_pageview_event,
          country_code: "DE",
          normalized_referrer: "test.localhost/t/topic/1",
          created_at: "2026-05-12",
        )
      end

      BrowserPageviewCountryDailyRollup.aggregate(
        start_date: "2026-05-01".to_date,
        end_date: "2026-05-14".to_date,
      )
      BrowserPageviewReferrerDailyRollup.aggregate(
        start_date: "2026-05-01".to_date,
        end_date: "2026-05-14".to_date,
      )

      dashboard.visit
      traffic = dashboard.site_traffic

      expect(traffic).to have_top_country_rows(
        [
          { country: "DE", name: traffic.country_name("DE"), percent: 70 },
          { country: "US", name: traffic.country_name("US"), percent: 20 },
          { country: "GB", name: traffic.country_name("GB"), percent: 10 },
        ],
      )
      expect(traffic).to have_top_referrer_rows(
        [
          { referrer: "news.ycombinator.com/item?id=42", percent: 67 },
          { referrer: "reddit.com/r/discourse", percent: 33 },
        ],
      )

      expect(traffic).to have_metric(traffic_text("kpi.direct_traffic.label"), "10%")

      traffic.hover_direct_traffic_tooltip
      expect(traffic).to have_direct_traffic_tooltip(traffic_text("kpi.direct_traffic.tooltip"))
    end

    it "lets admins identify the URLs that started the most browser entries in the selected period",
       time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
      {
        "/t/viral-topic/1" => 5,
        "/associate/secret-token" => 4,
        "/categories" => 3,
        "/email/unsubscribe/secret-key" => 2,
        "/faq" => 1,
      }.each do |entry_url, count|
        Fabricate(:browser_pageview_entry_url_daily_rollup, date: "2026-05-12", entry_url:, count:)
      end

      dashboard.visit_with_query(range: "custom", start_date: "2026-05-12", end_date: "2026-05-12")
      traffic = dashboard.site_traffic

      expect(traffic).to have_top_entry_url_rows(
        [
          { path: "/t/viral-topic/1", percent: 33, count: 5 },
          { path: "/associate/secret-token", percent: 27, count: 4 },
          { path: "/categories", percent: 20, count: 3 },
          { path: "/email/unsubscribe/secret-key", percent: 13, count: 2 },
          { path: "/faq", percent: 7, count: 1 },
        ],
      )

      traffic.click_top_entry_urls_drilldown
      expect(page).to have_current_path(
        "/admin/reports/top_entry_urls?end_date=2026-05-12&start_date=2026-05-12",
      )
    end

    it "shows empty states but keeps the report headers as drill-down links when no events qualify",
       time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
      dashboard.visit_with_query(range: "custom", start_date: "2026-05-02", end_date: "2026-05-14")
      traffic = dashboard.site_traffic

      expect(traffic).to have_top_countries_empty_state
      expect(traffic).to have_top_referrers_empty_state
      expect(traffic).to have_top_entry_urls_empty_state
      expect(traffic).to have_top_referrers_drilldown
      expect(traffic).to have_top_countries_drilldown
      expect(traffic).to have_top_entry_urls_drilldown
      expect(traffic).to have_no_metric(traffic_text("kpi.direct_traffic.label"))
    end

    it "drills into the full top referrers report scoped to the dashboard period",
       time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
      Fabricate(
        :browser_pageview_event,
        normalized_referrer: "news.ycombinator.com/item?id=42",
        created_at: "2026-05-12",
      )
      BrowserPageviewReferrerDailyRollup.aggregate(
        start_date: "2026-05-01".to_date,
        end_date: "2026-05-14".to_date,
      )

      dashboard.visit_with_query(range: "custom", start_date: "2026-05-01", end_date: "2026-05-12")
      dashboard.site_traffic.click_top_referrers_drilldown

      expect(page).to have_current_path(
        "/admin/reports/top_referrers_by_browser_pageviews?end_date=2026-05-12&start_date=2026-05-01",
      )
    end

    it "drills into the full top countries report scoped to the dashboard period",
       time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
      Fabricate(:browser_pageview_event, country_code: "US", created_at: "2026-05-12")
      BrowserPageviewCountryDailyRollup.aggregate(
        start_date: "2026-05-01".to_date,
        end_date: "2026-05-14".to_date,
      )

      dashboard.visit_with_query(range: "custom", start_date: "2026-05-01", end_date: "2026-05-12")
      dashboard.site_traffic.click_top_countries_drilldown

      expect(page).to have_current_path(
        "/admin/reports/top_countries_by_browser_pageviews?end_date=2026-05-12&start_date=2026-05-01",
      )
    end
  end

  context "with bounce rate and average session duration metrics" do
    it "shows staff the bounce rate and average session duration for the period",
       time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
      Fabricate(
        :browser_pageview_session_engagement_daily_rollup,
        date: Date.new(2026, 5, 12),
        logged_in: false,
        sessions: 8,
        bounced: 3,
        engaged_seconds_total: 480,
      )
      Fabricate(
        :browser_pageview_session_engagement_daily_rollup,
        date: Date.new(2026, 5, 12),
        logged_in: true,
        sessions: 12,
        bounced: 2,
        engaged_seconds_total: 720,
      )

      dashboard.visit
      traffic = dashboard.site_traffic

      expect(traffic).to have_bounce_rate("25%")
      expect(traffic).to have_average_session_duration(
        I18n.t("js.dates.tiny.x_minutes_seconds", minutes: 1, seconds: 0).tr("\u00A0", " "),
      )
    end

    it "shows staff a placeholder and tooltip when no visits fall in the period",
       time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
      dashboard.visit
      traffic = dashboard.site_traffic

      expect(traffic).to have_bounce_rate("—")
      expect(traffic).to have_average_session_duration("—")

      traffic.hover_bounce_rate_tooltip
      expect(traffic).to have_session_metric_tooltip(
        traffic_text("kpi.session_metrics.empty_tooltip"),
      )
    end
  end
end
