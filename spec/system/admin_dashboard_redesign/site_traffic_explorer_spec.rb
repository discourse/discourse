# frozen_string_literal: true

RSpec.describe "Admin Dashboard Redesign | Site Traffic Explorer" do
  fab!(:admin)

  let(:traffic) { PageObjects::Pages::AdminSiteTrafficExplorer.new }
  let(:date_range_picker) { PageObjects::Components::AdminDashboardDateRangePicker.new }
  let(:likely_crawlers) { I18n.t("admin_js.admin.site_traffic_explorer.series.likely_crawler") }
  let(:direct_or_unknown) { I18n.t("admin_site_traffic_explorer.direct_or_unknown") }

  def date_range(from, to)
    "#{date_range_picker.format_date(from, "ll")} – #{date_range_picker.format_date(to, "ll")}"
  end

  def seconds(count, key: "x_seconds")
    I18n.t("js.dates.tiny.#{key}", count:).tr("\u00A0", " ")
  end

  def traffic_types(*types)
    types.map { |type| I18n.t("admin_site_traffic_explorer.traffic_types.#{type}") }.join(", ")
  end

  before do
    SiteSetting.improved_crawler_detection = true
    SiteSetting.use_legacy_pageviews = false
    Discourse.stubs(:current_hostname).returns("test.localhost")
    DiscourseIpInfo
      .stubs(:get)
      .with { |_ip, **options| options[:resolve_hostname] != false }
      .returns({})
    DiscourseIpInfo
      .stubs(:get)
      .with { |ip, **options| ip.to_s == "192.0.2.1" && options[:resolve_hostname] == false }
      .returns(
        country_code: "US",
        country: "United States",
        asn: 64_496,
        organization: "Example Network",
      )
    DiscourseIpInfo
      .stubs(:get)
      .with { |ip, **options| ip.to_s == "198.51.100.2" && options[:resolve_hostname] == false }
      .returns(
        country_code: "GB",
        country: "United Kingdom",
        asn: 64_497,
        organization: "Example Network",
      )
    DiscourseIpInfo
      .stubs(:get)
      .with { |ip, **options| ip.to_s == "203.0.113.3" && options[:resolve_hostname] == false }
      .returns(
        country_code: "US",
        country: "United States",
        asn: 64_498,
        organization: "Example Network",
      )
  end

  it "lets an admin see anonymous traffic without a crawler series when detection is disabled",
     time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
    SiteSetting.improved_crawler_detection = false
    sign_in(admin)

    Fabricate(
      :browser_pageview_event,
      url: "/crawler-shaped-traffic",
      session_id: "crawler-shaped-session",
      score: CrawlerScorer::BOT_SCORE_THRESHOLD + 1,
      created_at: "2026-05-10 10:00:00",
    )

    traffic.visit(start_date: "2026-05-01", end_date: "2026-05-12")
    expect(traffic).to have_series_total(label: "anonymous-human", value: "1")
    expect(traffic).to have_no_series(label: "likely-crawler")
  end

  it "lets an admin see session KPIs formed from available raw pageviews",
     time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
    sign_in(admin)

    Fabricate(
      :browser_pageview_event,
      url: "/engaged-session",
      session_id: "engaged-session",
      created_at: "2026-05-14 10:00:00",
    )
    Fabricate(
      :browser_pageview_session_engagement,
      session_id: "engaged-session",
      engaged_seconds: 1,
    )
    Fabricate(
      :browser_pageview_event,
      url: "/active-session",
      session_id: "active-session",
      created_at: "2026-05-14 11:50:00",
    )
    Fabricate(
      :browser_pageview_session_engagement,
      session_id: "active-session",
      engaged_seconds: 0,
    )

    traffic.visit(start_date: "2026-05-14", end_date: "2026-05-14")
    expect(traffic).to have_metric(key: "distinct_sessions", value: "2")
    expect(traffic).to have_metric(key: "bounce_rate", value: "100%")
    half_a_second = "0#{I18n.t("js.number.format.separator")}5"
    expect(traffic).to have_metric(
      key: "average_session_duration",
      value: seconds(half_a_second, key: "x_seconds.other"),
    )
  end

  it "lets an admin preview traffic type filters before applying them",
     time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
    sign_in(admin)

    Fabricate(
      :browser_pageview_event,
      user_id: admin.id,
      session_id: "logged-in-session",
      created_at: "2026-05-10 10:00:00",
    )
    Fabricate(
      :browser_pageview_event,
      session_id: "anonymous-session",
      created_at: "2026-05-11 10:00:00",
    )
    Fabricate(
      :browser_pageview_event,
      session_id: "crawler-session",
      score: CrawlerScorer::BOT_SCORE_THRESHOLD + 1,
      created_at: "2026-05-12 10:00:00",
    )

    traffic.visit(start_date: "2026-05-01", end_date: "2026-05-12")
    expect(traffic).to have_selected_legend_item(label: likely_crawlers)

    traffic.toggle_chart_legend(label: likely_crawlers)

    expect(traffic).to have_deselected_legend_item(label: likely_crawlers)
    expect(traffic).to have_apply_filters(count: 2)

    traffic.toggle_chart_legend(label: likely_crawlers)

    expect(traffic).to have_selected_legend_item(label: likely_crawlers)
    expect(traffic).to have_no_apply_filters

    traffic.toggle_chart_legend(label: likely_crawlers)
    traffic.apply_filters

    expect(traffic).to have_deselected_legend_item(label: likely_crawlers)
    expect(traffic).to have_series_total(label: "likely-crawler", value: "0")
  end

  it "lets an admin investigate traffic with dates and filters",
     time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
    sign_in(admin)

    chrome = "Mozilla/5.0 AppleWebKit/537.36 Chrome/124.0.0.0 Safari/537.36"
    firefox = "Mozilla/5.0 Firefox/126.0"

    events = [
      {
        url: "https://test.localhost/latest/?campaign=secret#section",
        country_code: "US",
        asn: 64_496,
        ip_address: "192.0.2.1",
        user_agent: chrome,
        language: "en-US",
        user_id: admin.id,
        session_id: "logged-in-session",
        normalized_referrer: "search.example/results?q=discourse",
        normalized_referrer_version: BrowserPageviewEventUrlNormalizer::REFERRER_VERSION,
        created_at: "2026-05-10 10:00:00",
      },
      {
        url: "https://test.localhost/top?sort=popular",
        country_code: "US",
        asn: 64_496,
        ip_address: "192.0.2.1",
        user_agent: chrome,
        language: "en-US",
        user_id: admin.id,
        session_id: "logged-in-session",
        normalized_referrer: "test.localhost/latest",
        normalized_referrer_version: BrowserPageviewEventUrlNormalizer::REFERRER_VERSION,
        created_at: "2026-05-10 10:01:00",
      },
      {
        url: "/top",
        country_code: "GB",
        asn: 64_497,
        ip_address: "198.51.100.2",
        user_agent: firefox,
        language: "en-GB",
        session_id: "anonymous-session",
        created_at: "2026-05-11 10:00:00",
      },
      {
        url: "/hot",
        country_code: "US",
        asn: 64_498,
        ip_address: "203.0.113.3",
        user_agent: chrome,
        session_id: "crawler-session",
        score: CrawlerScorer::BOT_SCORE_THRESHOLD + 1,
        created_at: "2026-05-12 10:00:00",
      },
    ]
    events.each { |attributes| Fabricate(:browser_pageview_event, **attributes) }

    Fabricate(
      :browser_pageview_session_engagement,
      session_id: "logged-in-session",
      engaged_seconds: 60,
    )
    Fabricate(
      :browser_pageview_session_engagement,
      session_id: "anonymous-session",
      engaged_seconds: 0,
    )
    Fabricate(
      :browser_pageview_session_engagement,
      session_id: "crawler-session",
      engaged_seconds: 0,
    )

    traffic.visit(start_date: "2026-05-01", end_date: "2026-05-12")

    expect(traffic).to have_page_title
    expect(traffic).to have_date_range(date_range("2026-05-01", "2026-05-12"))
    expect(traffic).to have_no_filter_pills
    expect(traffic).to have_metric(key: "distinct_sessions", value: "3")
    expect(traffic).to have_metric(key: "logged_in_share", value: "50%")
    expect(traffic).to have_metric(key: "bounce_rate", value: "67%")
    expect(traffic).to have_metric(key: "average_session_duration", value: seconds(20))
    expect(traffic).to have_series_total(label: "logged-in-human", value: "2")
    expect(traffic).to have_series_total(label: "anonymous-human", value: "1")
    expect(traffic).to have_series_total(label: "likely-crawler", value: "1")
    expect(traffic).to have_no_partial_data_warning

    traffic.visit(
      start_date: "2026-05-01",
      end_date: "2026-05-12",
      traffic_type: "logged_in,anonymous",
    )
    expect(traffic).to have_grouped_filter_pill(
      dimension: "traffic_type",
      label: "#{traffic.filter_name("traffic_type")}: #{traffic_types("logged_in", "anonymous")}",
    )
    expect(traffic).to have_metric(key: "distinct_sessions", value: "2")
    expect(traffic).to have_series_total(label: "logged-in-human", value: "2")
    expect(traffic).to have_series_total(label: "anonymous-human", value: "1")
    expect(traffic).to have_series_total(label: "likely-crawler", value: "0")
    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?end_date=2026-05-12&range=custom&start_date=2026-05-01&traffic_type=logged_in%2Canonymous",
    )

    traffic.go_back
    expect(traffic).to have_no_filter_pills

    traffic.go_forward
    expect(traffic).to have_grouped_filter_pill(
      dimension: "traffic_type",
      label: "#{traffic.filter_name("traffic_type")}: #{traffic_types("logged_in", "anonymous")}",
    )
    expect(traffic).to have_metric(key: "distinct_sessions", value: "2")

    traffic.remove_filter("traffic_type")
    expect(traffic).to have_no_filter_pills

    traffic.visit(start_date: "2026-05-01", end_date: "2026-05-12", traffic_type: "likely_crawler")
    expect(traffic).to have_filter_pill(
      dimension: "traffic_type",
      label: traffic_types("likely_crawler"),
    )
    expect(traffic).to have_metric(key: "distinct_sessions", value: "1")
    expect(traffic).to have_series_total(label: "logged-in-human", value: "0")
    expect(traffic).to have_series_total(label: "anonymous-human", value: "0")
    expect(traffic).to have_series_total(label: "likely-crawler", value: "1")
    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?end_date=2026-05-12&range=custom&start_date=2026-05-01&traffic_type=likely_crawler",
    )
    traffic.remove_filter("traffic_type", label: traffic_types("likely_crawler"))

    expect(traffic).to have_card_tabs(card: "acquisition", tabs: %w[referrers countries networks])
    expect(traffic).to have_card_tabs(card: "pages", tabs: %w[top_urls entry_urls])
    expect(traffic).to have_card_tabs(card: "visitors", tabs: %w[browsers languages ip_addresses])
    expect(traffic).to have_row(card: "acquisition", label: direct_or_unknown, count: "2")
    expect(traffic).to have_row(
      card: "acquisition",
      label: "search.example/results?q=discourse",
      count: "1",
    )
    expect(traffic).to have_row(card: "pages", label: "/top", count: "2")
    expect(traffic).to have_url_link(card: "pages", label: "/top", href: "/top")

    traffic.select_tab(card: "pages", tab: "entry_urls")
    expect(traffic).to have_row(card: "pages", label: "/latest", count: "1")
    expect(traffic).to have_url_link(card: "pages", label: "/latest", href: "/latest")
    traffic.filter_by_clicking_row(card: "pages", label: "/latest")
    expect(traffic).to have_filter_pill(dimension: "entry_url", label: "/latest")
    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?end_date=2026-05-12&entry_url=%2Flatest&range=custom&start_date=2026-05-01",
    )
    traffic.remove_filter("entry_url")

    traffic.filter_row(card: "acquisition", label: direct_or_unknown)
    expect(traffic).to have_filter_pill(dimension: "referrer", label: direct_or_unknown)
    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?end_date=2026-05-12&range=custom&referrer=&start_date=2026-05-01",
    )
    traffic.remove_filter("referrer")

    traffic.filter_row(card: "acquisition", label: "search.example/results?q=discourse")
    expect(traffic).to have_filter_pill(
      dimension: "referrer",
      label: "search.example/results?q=discourse",
    )
    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?end_date=2026-05-12&range=custom&referrer=search.example%2Fresults%3Fq%3Ddiscourse&start_date=2026-05-01",
    )
    traffic.remove_filter("referrer")

    traffic.select_tab(card: "acquisition", tab: "networks")
    traffic.filter_row(card: "acquisition", label: "Example Network (AS64496)")
    expect(traffic).to have_filter_pill(dimension: "network", label: "Example Network (AS64496)")
    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?end_date=2026-05-12&network=AS64496&range=custom&start_date=2026-05-01",
    )
    traffic.remove_filter("network")

    traffic.select_tab(card: "visitors", tab: "browsers")
    traffic.filter_row(card: "visitors", label: I18n.t("browsers.chrome"))
    expect(traffic).to have_filter_pill(dimension: "browser", label: I18n.t("browsers.chrome"))
    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?browser=chrome&end_date=2026-05-12&range=custom&start_date=2026-05-01",
    )
    traffic.remove_filter("browser")

    traffic.select_tab(card: "visitors", tab: "languages")
    expect(traffic).to have_row(card: "visitors", label: traffic.language_name("en"), count: "3")
    traffic.filter_row(card: "visitors", label: traffic.language_name("en"))
    expect(traffic).to have_filter_pill(dimension: "language", label: traffic.language_name("en"))
    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?end_date=2026-05-12&language=en&range=custom&start_date=2026-05-01",
    )
    traffic.remove_filter("language")

    traffic.select_tab(card: "visitors", tab: "languages")
    traffic.filter_row(card: "visitors", label: I18n.t("admin_site_traffic_explorer.unknown"))
    expect(traffic).to have_filter_pill(
      dimension: "language",
      label: I18n.t("admin_site_traffic_explorer.unknown"),
    )
    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?end_date=2026-05-12&language=&range=custom&start_date=2026-05-01",
    )
    traffic.remove_filter("language")

    traffic.select_tab(card: "acquisition", tab: "countries")
    traffic.filter_row(card: "acquisition", label: traffic.country_name("US"))
    expect(traffic).to have_filter_pill(dimension: "country", label: traffic.country_name("US"))
    expect(traffic).to have_metric(key: "logged_in_share", value: "67%")
    expect(traffic).to have_metric(key: "distinct_sessions", value: "2")
    expect(traffic).to have_metric(key: "bounce_rate", value: "50%")
    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?country=US&end_date=2026-05-12&range=custom&start_date=2026-05-01",
    )

    traffic.remove_filter("country")
    traffic.select_tab(card: "acquisition", tab: "countries")
    traffic.filter_row(card: "acquisition", label: traffic.country_name("GB"))
    expect(traffic).to have_filter_pill(dimension: "country", label: traffic.country_name("GB"))

    traffic.remove_filter("country")
    traffic.select_tab(card: "acquisition", tab: "countries")
    traffic.filter_row(card: "acquisition", label: traffic.country_name("US"))
    expect(traffic).to have_filter_pill(dimension: "country", label: traffic.country_name("US"))

    traffic.select_tab(card: "pages", tab: "top_urls")
    traffic.filter_row(card: "pages", label: "/top")
    expect(traffic).to have_filter_pill(dimension: "country", label: traffic.country_name("US"))
    expect(traffic).to have_filter_pill(dimension: "top_url", label: "/top")
    expect(traffic).to have_metric(key: "distinct_sessions", value: "1")
    expect(traffic).to have_metric(key: "bounce_rate", value: "0%")
    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?country=US&end_date=2026-05-12&range=custom&start_date=2026-05-01&top_url=%2Ftop",
    )

    traffic.select_tab(card: "visitors", tab: "ip_addresses")
    traffic.filter_row(card: "visitors", label: "192.0.2.1")
    expect(traffic).to have_filter_pill(dimension: "ip", label: "192.0.2.1")
    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?country=US&end_date=2026-05-12&ip=192.0.2.1&range=custom&start_date=2026-05-01&top_url=%2Ftop",
    )

    page.refresh

    expect(traffic).to have_filter_pill(dimension: "country", label: traffic.country_name("US"))
    expect(traffic).to have_filter_pill(dimension: "top_url", label: "/top")
    expect(traffic).to have_filter_pill(dimension: "ip", label: "192.0.2.1")
    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?country=US&end_date=2026-05-12&ip=192.0.2.1&range=custom&start_date=2026-05-01&top_url=%2Ftop",
    )

    traffic.remove_filter("country")
    traffic.remove_filter("top_url")
    traffic.remove_filter("ip")

    expect(traffic).to have_no_filter_pills

    traffic.select_date_preset("last_7_days")

    expect(traffic).to have_date_range(I18n.t("js.date_range_picker.presets.last_7_days"))
    expect(page).to have_current_path("/admin/dashboard/site-traffic-explorer?range=last_7_days")

    traffic.select_custom_date_range(start_date: "2026-05-01", end_date: "2026-05-12")

    expect(traffic).to have_date_range(date_range("2026-05-01", "2026-05-12"))
    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?end_date=2026-05-12&range=custom&start_date=2026-05-01",
    )
  end

  it "lets an admin filter additional results from an expanded table",
     time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
    sign_in(admin)

    additional_paths = []
    9.times do |index|
      topic = Fabricate(:topic, title: "Traffic topic #{index}")
      path = "/t/#{topic.slug}/#{topic.id}"
      additional_paths << path if index >= 7
      event_count = 9 - index
      event_count.times do |event_index|
        Fabricate(
          :browser_pageview_event,
          url: path,
          topic_id: topic.id,
          created_at: Time.zone.local(2026, 5, 10, 10, index, event_index),
        )
      end
    end

    traffic.visit(start_date: "2026-05-01", end_date: "2026-05-12")
    traffic.select_filter_row(card: "visitors", label: I18n.t("browsers.unknown"))

    traffic.expand("pages")
    top_urls = I18n.t("admin_js.admin.site_traffic_explorer.dimensions.top_urls")

    expect(traffic).to have_expanded_breakdown(title: top_urls)
    additional_paths.each { |path| expect(traffic).to have_expanded_url_link(label: path) }

    additional_paths.each { |path| traffic.select_expanded_filter_row(label: path) }

    expect(traffic).to have_expanded_breakdown(title: top_urls)
    traffic.apply_expanded_filters

    expect(traffic).to have_grouped_filter_pill(
      dimension: "top_url",
      label: "#{traffic.filter_name("top_url")}: #{additional_paths.first(2).join(", ")}",
    )
    expect(traffic).to have_filter_pill(dimension: "browser", label: I18n.t("browsers.unknown"))
    expect(traffic).to have_no_expanded_breakdown
    expect(traffic).to have_apply_filters(count: 3)
    traffic.apply_filters

    expect(traffic).to have_no_apply_filters
    expected_path =
      "/admin/dashboard/site-traffic-explorer?browser=unknown&end_date=2026-05-12&" \
        "range=custom&start_date=2026-05-01&" \
        "top_url=#{ERB::Util.url_encode(additional_paths.to_json)}"
    expect(page).to have_current_path(expected_path)
  end

  it "lets an admin review and apply several filter values together",
     time: Time.zone.local(2026, 5, 14, 12, 0, 0) do
    sign_in(admin)

    [
      %w[/first one.example US first-session],
      %w[/second two.example US second-session],
      %w[/third one.example GB third-session],
      ["/fourth", nil, "US", "fourth-session"],
      %w[/fifth three.example US fifth-session],
    ].each do |url, normalized_referrer, country_code, session_id|
      Fabricate(
        :browser_pageview_event,
        url: url,
        country_code: country_code,
        ip_address: country_code == "US" ? "192.0.2.1" : "198.51.100.2",
        normalized_referrer: normalized_referrer,
        normalized_referrer_version: BrowserPageviewEventUrlNormalizer::REFERRER_VERSION,
        session_id: session_id,
        created_at: "2026-05-10 10:00:00",
      )
    end

    traffic.visit(start_date: "2026-05-01", end_date: "2026-05-12")

    traffic.select_filter_row(card: "acquisition", label: "one.example")
    traffic.select_filter_row(card: "acquisition", label: "two.example")
    traffic.select_filter_row(card: "acquisition", label: "three.example")
    traffic.select_filter_row(card: "acquisition", label: direct_or_unknown)
    traffic.select_tab(card: "acquisition", tab: "countries")
    traffic.select_filter_row(card: "acquisition", label: traffic.country_name("US"))

    expect(traffic).to have_grouped_filter_pill(
      dimension: "referrer",
      label: "#{traffic.filter_name("referrer")}: one.example, two.example, three.example +1",
    )
    expect(traffic).to have_filter_pill(dimension: "country", label: traffic.country_name("US"))
    expect(traffic).to have_apply_filters(count: 5)
    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?end_date=2026-05-12&range=custom&start_date=2026-05-01",
    )

    traffic.expand_filter_pill("referrer")

    expect(traffic).to have_filter_dropdown(
      values: ["one.example", "two.example", "three.example", direct_or_unknown],
    )
    traffic.remove_filter_value("three.example")

    expect(traffic).to have_filter_dropdown(
      values: ["one.example", "two.example", direct_or_unknown],
    )
    traffic.expand_filter_pill("referrer")

    expect(traffic).to have_grouped_filter_pill(
      dimension: "referrer",
      label: "#{traffic.filter_name("referrer")}: one.example, two.example, #{direct_or_unknown}",
    )

    traffic.select_tab(card: "acquisition", tab: "referrers")

    expect(traffic).to have_filter_row_selected(card: "acquisition", label: "one.example")
    expect(traffic).to have_filter_row_unselected(card: "acquisition", label: "three.example")

    traffic.select_filter_row(card: "acquisition", label: direct_or_unknown)
    traffic.select_filter_row(card: "acquisition", label: "three.example")
    traffic.apply_filters

    expect(traffic).to have_grouped_filter_pill(
      dimension: "referrer",
      label: "#{traffic.filter_name("referrer")}: one.example, two.example, three.example",
    )
    expect(traffic).to have_no_apply_filters
    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?country=US&end_date=2026-05-12&range=custom&referrer=%5B%22one.example%22%2C%22two.example%22%2C%22three.example%22%5D&start_date=2026-05-01",
    )
    expect(traffic).to have_rows(
      card: "acquisition",
      rows: [
        { label: "one.example", count: "1" },
        { label: "two.example", count: "1" },
        { label: "three.example", count: "1" },
      ],
    )

    traffic.select_tab(card: "acquisition", tab: "countries")

    expect(traffic).to have_rows(
      card: "acquisition",
      rows: [{ label: traffic.country_name("US"), count: "3" }],
    )

    page.refresh

    expect(traffic).to have_grouped_filter_pill(
      dimension: "referrer",
      label: "#{traffic.filter_name("referrer")}: one.example, two.example, three.example",
    )
    expect(traffic).to have_filter_pill(dimension: "country", label: traffic.country_name("US"))

    traffic.clear_all

    expect(traffic).to have_no_filter_pills
    expect(page).to have_current_path(
      "/admin/dashboard/site-traffic-explorer?end_date=2026-05-12&range=custom&start_date=2026-05-01",
    )
  end

  it "warns an admin when the selected range has incomplete traffic data",
     time: Time.zone.local(2026, 8, 20, 12, 0, 0),
     timezone: "Asia/Singapore" do
    sign_in(admin)
    SiteSetting.site_traffic_explorer_event_limit = 2

    [
      ["/first-retained", "2026-08-17 21:00:00"],
      ["/middle-retained", "2026-08-17 22:27:00"],
      ["/latest-retained", "2026-08-17 23:00:00"],
    ].each do |url, created_at|
      Fabricate(
        :browser_pageview_event,
        url: url,
        session_id: url.delete_prefix("/"),
        created_at: created_at,
      )
    end

    traffic.visit(start_date: "2026-05-01", end_date: "2026-08-17")

    pageview_limit_start = Time.utc(2026, 8, 17, 22, 27)
    expect(traffic).to have_partial_data_warning(
      reason:
        I18n.t(
          "admin_js.admin.site_traffic_explorer.partial.combined",
          limit: 2,
          pageviewLimitDate: traffic.format_utc_time(pageview_limit_start, "ll"),
          pageviewLimitTime: traffic.format_utc_time(pageview_limit_start, "LT"),
          date: date_range_picker.format_date("2026-05-20", "ll"),
        ),
    )
  end

  it "tells an admin when no pageviews match" do
    sign_in(admin)

    traffic.visit(start_date: "2026-05-01", end_date: "2026-05-12")

    expect(traffic).to have_empty_state
  end
end
