# frozen_string_literal: true

RSpec.describe Admin::DashboardController do
  fab!(:admin)
  fab!(:moderator)
  fab!(:user)

  before { Jobs::CallDiscourseHub.any_instance.stubs(:execute).returns(true) }

  def configure_dashboard_sections(visible_ids)
    hidden = AdminDashboardSectionConfiguration::KNOWN_SECTIONS - visible_ids
    ordered =
      visible_ids.map { |id| { id: id, visible: true } } +
        hidden.map { |id| { id: id, visible: false } }
    AdminDashboardSectionConfiguration.update(ordered, actor: Discourse.system_user)
  end

  def populate_new_features(date1 = nil, date2 = nil)
    sample_features = [
      {
        "id" => "1",
        "emoji" => "🤾",
        "title" => "Cool Beans",
        "description" => "Now beans are included",
        "created_at" => date1 || 40.minutes.ago,
      },
      {
        "id" => "2",
        "emoji" => "🙈",
        "title" => "Fancy Legumes",
        "description" => "Legumes too!",
        "created_at" => date2 || 20.minutes.ago,
      },
    ]

    DiscourseUpdates.update_new_features(MultiJson.dump(sample_features))
  end

  describe "#show" do
    # parity: dashboard.api.preload
    it "preloads the same dashboard metadata as the JSON endpoint for staff" do
      configure_dashboard_sections(%w[traffic highlights])

      [admin, moderator].each do |staff|
        sign_in(staff)
        get "/admin"
        preloaded = JSON.parse(Nokogiri.HTML5(response.body).at_css("#data-preloaded").text)
        dashboard = JSON.parse(preloaded.fetch("adminDashboard"))

        get "/admin/dashboard.json"
        expect(dashboard).to eq(response.parsed_body)
        expect(dashboard.key?("configuration")).to eq(staff.admin?)
      end
    end
  end

  describe "#index" do
    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      # parity: dashboard.api.denies-access-404-response
      it "denies access with a 404 response" do
        get "/admin/dashboard.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    context "when anonymous" do
      # parity: dashboard.api.denies-access-404-response-2
      it "denies access with a 404 response" do
        get "/admin/dashboard.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end

    describe "sections payload" do
      before do
        Discourse.cache.clear
        sign_in(admin)
      end

      # parity: dashboard.api.returns-sections-ordered-array-id
      # parity: dashboard.api.omits-hidden-sections-data-payload
      it "lists visible sections in order without their report data" do
        configure_dashboard_sections(%w[reports highlights])
        get "/admin/dashboard.json"
        expect(response.parsed_body["sections"]).to eq(
          [{ "id" => "reports" }, { "id" => "highlights" }],
        )
      end

      # parity: dashboard.api.layout
      it "reserves space only for reports visible to the viewer" do
        AdminDashboardReport.delete_all
        AdminDashboardReport.create!(source: "core_report", identifier: "signups", rows: 2, cols: 2)
        AdminDashboardReport.create!(source: "core_report", identifier: "unavailable")
        configure_dashboard_sections(%w[reports highlights])

        get "/admin/dashboard.json"

        expect(response.parsed_body.dig("layout", "reports")).to eq([{ "rows" => 2, "cols" => 2 }])
        expect(response.parsed_body.dig("layout", "highlights")).to include("new_signups")
      end

      # parity: dashboard.api.moderators-returns-sections-payload
      it "allows moderators and returns the sections payload" do
        sign_in(moderator)

        get "/admin/dashboard.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["sections"].map { |section| section["id"] }).to include(
          "highlights",
          "traffic",
        )
      end

      # parity: dashboard.api.omits-version-check-enabled
      it "omits version_check when enabled for the admin" do
        SiteSetting.version_checks = true

        get "/admin/dashboard.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body).not_to have_key("version_check")
      end
    end

    describe "problems payload" do
      before { Discourse.cache.clear }

      fab!(:starttls_problem) do
        Fabricate(:admin_notice, identifier: "starttls_disabled", priority: "high")
      end

      fab!(:host_names_problem) do
        Fabricate(:admin_notice, identifier: "host_names", priority: "low")
      end

      # parity: dashboard.api.returns-every-active-problem-check
      it "returns every active problem check in a top-level problems key for an admin" do
        sign_in(admin)

        get "/admin/dashboard.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["problems"]).to match_array(
          [
            {
              "id" => starttls_problem.id,
              "priority" => "high",
              "message" => starttls_problem.message,
              "identifier" => "starttls_disabled",
            },
            {
              "id" => host_names_problem.id,
              "priority" => "low",
              "message" => host_names_problem.message,
              "identifier" => "host_names",
            },
          ],
        )
      end

      # parity: dashboard.api.returns-every-active-problem-check-2
      it "returns every active problem check in a top-level problems key for a moderator" do
        sign_in(moderator)

        get "/admin/dashboard.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["problems"]).to match_array(
          [
            {
              "id" => starttls_problem.id,
              "priority" => "high",
              "message" => starttls_problem.message,
              "identifier" => "starttls_disabled",
            },
            {
              "id" => host_names_problem.id,
              "priority" => "low",
              "message" => host_names_problem.message,
              "identifier" => "host_names",
            },
          ],
        )
      end
    end

    describe "configuration payload" do
      before { Discourse.cache.clear }

      # parity: dashboard.api.included-lists-every-known-section
      it "is included for admins and lists every known section with a visibility flag" do
        configure_dashboard_sections(%w[highlights reports])
        sign_in(admin)

        get "/admin/dashboard.json"

        configuration = response.parsed_body["configuration"]
        expect(configuration).to be_present

        ids = configuration["sections"].map { |s| s["id"] }
        expect(ids).to match_array(%w[highlights reports traffic engagement search system])

        visible = configuration["sections"].select { |s| s["visible"] }.map { |s| s["id"] }
        expect(visible).to eq(%w[highlights reports])
      end

      # parity: dashboard.api.only-exposes-system-section-version
      it "only exposes the system section when version checks are enabled" do
        configure_dashboard_sections(["system"])
        SiteSetting.version_checks = false
        sign_in(admin)

        get "/admin/dashboard.json"

        expect(response.parsed_body["sections"].map { |section| section["id"] }).not_to include(
          "system",
        )
        expect(
          response.parsed_body.dig("configuration", "sections").map { |section| section["id"] },
        ).not_to include("system")

        SiteSetting.version_checks = true

        get "/admin/dashboard.json"

        expect(response.parsed_body["sections"].map { |section| section["id"] }).to include(
          "system",
        )
        expect(
          response.parsed_body.dig("configuration", "sections").map { |section| section["id"] },
        ).to include("system")
      end

      # parity: dashboard.api.omitted-moderators
      it "is omitted for moderators" do
        sign_in(moderator)

        get "/admin/dashboard.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body).not_to have_key("configuration")
      end
    end
  end

  describe "#section" do
    before do
      Discourse.cache.clear
      sign_in(admin)
    end

    context "with highlights_data" do
      let(:highlights_data) { response.parsed_body["data"] }

      # parity: dashboard.api.returns-highlights-payload-selected-dates
      it "returns the highlights payload for the selected dates" do
        Fabricate(:user, created_at: Time.zone.local(2026, 4, 10))
        Fabricate(:user, created_at: Time.zone.local(2026, 4, 15))
        Fabricate(:user, created_at: Time.zone.local(2026, 3, 10))

        get "/admin/dashboard/sections/highlights.json",
            params: {
              start_date: "2026-04-01",
              end_date: "2026-04-28",
            }

        expect(response.status).to eq(200)
        expect(highlights_data).to eq(
          "kpis" => [
            {
              "type" => "new_signups",
              "value" => 2,
              "previous_value" => 1,
              "percent_change" => 100.0,
              "report_type" => "signups",
              "report_query" => {
                "start_date" => "2026-04-01",
                "end_date" => "2026-04-28",
              },
            },
            {
              "type" => "dau_mau",
              "value" => nil,
              "previous_value" => nil,
              "percent_change" => nil,
              "report_type" => "dau_by_mau",
              "report_query" => {
                "start_date" => "2026-04-01",
                "end_date" => "2026-04-28",
              },
            },
            {
              "type" => "new_contributors",
              "value" => nil,
              "previous_value" => 0,
              "percent_change" => nil,
              "report_type" => "new_contributors",
              "report_query" => {
                "start_date" => "2026-04-01",
                "end_date" => "2026-04-28",
              },
            },
          ],
        )
      end
    end

    context "with traffic_data" do
      let(:traffic_data) { response.parsed_body["data"] }

      # parity: dashboard.api.returns-site-traffic-payload-selected
      it "returns the site traffic payload for the selected dates" do
        SiteSetting.use_legacy_pageviews = false
        SiteSetting.embed_topics_list = true

        Fabricate(:embeddable_host)
        Fabricate(:logged_in_browser_application_request, date: "2026-04-28", count: 1)
        Fabricate(:anonymous_browser_application_request, date: "2026-04-29", count: 2)

        Fabricate(:logged_in_browser_application_request, date: "2026-05-01", count: 10)
        Fabricate(:anonymous_browser_application_request, date: "2026-05-02", count: 20)

        Fabricate(:embedded_application_request, date: "2026-05-02", count: 4)
        Fabricate(:crawler_application_request, date: "2026-05-03", count: 3)

        get "/admin/dashboard/sections/traffic.json",
            params: {
              start_date: "2026-05-01",
              end_date: "2026-05-03",
            }

        expect(traffic_data).to eq(
          "kpis" => {
            "browser_pageviews" => {
              "value" => 30,
              "percent_change" => 900,
              "comparison_period" => {
                "start_date" => "2026-04-28",
                "end_date" => "2026-04-30",
              },
            },
            "logged_in_share" => {
              "value" => 33,
            },
            "bounce_rate" => {
              "value" => nil,
            },
            "average_session_duration_seconds" => {
              "value" => nil,
            },
          },
          "pageview_series" => [
            {
              "req" => "page_view_logged_in_browser",
              "label" => I18n.t("reports.site_traffic.xaxis.page_view_logged_in_browser"),
              "color" => "#4B3CE0",
              "data" => [
                { "x" => "2026-05-01", "y" => 10 },
                { "x" => "2026-05-02", "y" => 0 },
                { "x" => "2026-05-03", "y" => 0 },
              ],
            },
            {
              "req" => "page_view_anon_browser",
              "label" => I18n.t("reports.site_traffic.xaxis.page_view_anon_browser"),
              "color" => "#9C8DEC",
              "data" => [
                { "x" => "2026-05-01", "y" => 0 },
                { "x" => "2026-05-02", "y" => 20 },
                { "x" => "2026-05-03", "y" => 0 },
              ],
            },
            {
              "req" => "page_view_embed",
              "label" => I18n.t("reports.site_traffic.xaxis.page_view_embed"),
              "color" => "#E6E1F8",
              "data" => [
                { "x" => "2026-05-01", "y" => 0 },
                { "x" => "2026-05-02", "y" => 4 },
                { "x" => "2026-05-03", "y" => 0 },
              ],
            },
            {
              "req" => "page_view_crawler",
              "label" => I18n.t("reports.site_traffic.xaxis.page_view_crawler"),
              "color" => "#D5CDF7",
              "data" => [
                { "x" => "2026-05-01", "y" => 0 },
                { "x" => "2026-05-02", "y" => 0 },
                { "x" => "2026-05-03", "y" => 3 },
              ],
            },
          ],
          "cards" => [
            { "id" => "top_referrers", "report" => "top_referrers_by_browser_pageviews" },
            { "id" => "top_entry_urls", "report" => "top_entry_urls" },
            { "id" => "top_countries", "report" => "top_countries_by_browser_pageviews" },
          ],
        )
      end

      # parity: dashboard.api.not-expose-only-browser-pageview
      it "omits card descriptors for moderators" do
        SiteSetting.use_legacy_pageviews = false
        sign_in(moderator)
        get "/admin/dashboard/sections/traffic.json"
        expect(response.status).to eq(200)
        expect(traffic_data).not_to have_key("cards")
      end
    end

    context "with search_data" do
      let(:search_data) { response.parsed_body["data"] }

      # parity: dashboard.api.returns-search-payload-selected-dates
      it "returns the search payload for the selected dates" do
        configure_dashboard_sections(%w[search])
        member = Fabricate(:user)
        Fabricate(:clicked_search_log, term: "ruby", user: member, created_at: "2026-05-02 10:00")
        Fabricate(:search_log, term: "ruby", user: member, created_at: "2026-05-02 11:00")

        get "/admin/dashboard/sections/search.json",
            params: {
              start_date: "2026-05-01",
              end_date: "2026-05-07",
            }

        expect(response.status).to eq(200)
        expect(search_data).to eq(
          "logging_enabled" => true,
          "search_type" => "non_staff_only",
          "kpis" => {
            "total_searches" => {
              "value" => 2,
              "previous_value" => 0,
            },
            "no_result_rate" => {
              "value" => 0,
              "previous_value" => nil,
              "exceeds_threshold" => false,
            },
          },
          "trending" => [{ "term" => "ruby", "searches" => 2 }],
          "trending_period" => "weekly",
          "content_gaps" => [],
        )
      end
    end

    def signups_kpi_value
      response.parsed_body["data"]["kpis"].find { |kpi| kpi["type"] == "new_signups" }["value"]
    end
    # parity: dashboard.api.serves-default-window-warmed-report
    it "serves the default window from the warmed report cache" do
      configure_dashboard_sections(%w[highlights])
      admin.update!(last_seen_at: 1.hour.ago)
      params = { start_date: 29.days.ago.to_date.to_s, end_date: Time.zone.now.to_date.to_s }

      Jobs::WarmDashboardReports.new.execute({})
      Fabricate(:user, created_at: 2.days.ago)

      get "/admin/dashboard/sections/highlights.json", params: params
      warmed_signups = signups_kpi_value

      Discourse.cache.clear
      get "/admin/dashboard/sections/highlights.json", params: params

      expect(signups_kpi_value).to eq(warmed_signups + 1)
    end

    # parity: dashboard.api.falls-back-default-dates-date
    it "falls back to default dates when section date params are malformed" do
      get "/admin/dashboard/sections/highlights.json",
          params: {
            start_date: "garbage",
            end_date: "also-garbage",
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body["data"]).to be_present

      get "/admin/dashboard/sections/traffic.json",
          params: {
            start_date: "garbage",
            end_date: "also-garbage",
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body["data"]).to be_present
    end

    # parity: dashboard.api.includes-built-engagement-data-section
    it "returns built engagement data from its section endpoint" do
      configure_dashboard_sections(%w[highlights engagement])

      get "/admin/dashboard/sections/engagement.json"

      expect(response.parsed_body["data"]).to include("kpis", "trust_level_pipeline")
    end

    describe "reports section data" do
      before { AdminDashboardReport.delete_all }

      def reports_data
        response.parsed_body["data"]
      end

      # parity: dashboard.api.returns-empty-items-list-no
      it "returns an empty items list when no rows exist" do
        get "/admin/dashboard/sections/reports.json"

        expect(response.status).to eq(200)
        expect(reports_data["items"]).to eq([])
      end

      # parity: dashboard.api.serializes-configured-rows-resolved-registered
      it "serializes configured rows resolved via the registered providers" do
        AdminDashboardReport.create!(source: "core_report", identifier: "signups", position: 0)

        get "/admin/dashboard/sections/reports.json"

        items = reports_data["items"]
        expect(items.size).to eq(1)
        expect(items.first).to include("source" => "core_report", "identifier" => "signups")
        expect(items.first["title"]).to be_present
      end
    end

    # parity: dashboard.api.section.plugin
    it "returns a registered plugin section through the same staff endpoint" do
      plugin = Plugin::Instance.new
      plugin.register_admin_dashboard_section(
        id: "support",
      ) do |start_date:, end_date:, current_user:|
        { start_date:, end_date:, username: current_user.username }
      end
      sign_in(moderator)

      get "/admin/dashboard/sections/support.json",
          params: {
            start_date: "2026-05-01",
            end_date: "2026-05-07",
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(
        "id" => "support",
        "data" => {
          "start_date" => "2026-05-01",
          "end_date" => "2026-05-07",
          "username" => moderator.username,
        },
      )
    ensure
      DiscoursePluginRegistry._raw_admin_dashboard_sections.reject! do |entry|
        entry[:value][:id] == "support"
      end
    end

    # parity: dashboard.api.returns-successful-sections-another-section
    it "returns an isolated error response when a section loader fails" do
      plugin = Plugin::Instance.new
      plugin.register_admin_dashboard_section(id: "failing_support") do
        raise StandardError, "private failure detail"
      end
      sign_in(admin)

      get "/admin/dashboard/sections/failing_support.json"

      expect(response.status).to eq(500)
      expect(response.parsed_body).to eq("id" => "failing_support", "error" => true)
    ensure
      DiscoursePluginRegistry._raw_admin_dashboard_sections.reject! do |entry|
        entry[:value][:id] == "failing_support"
      end
    end

    # parity: dashboard.api.section.unknown
    it "returns 404 for unknown, hidden, and disabled plugin sections" do
      plugin = Plugin::Instance.new
      plugin.register_admin_dashboard_section(id: "disabled_support", enabled: -> { false }) do
        { status: "unavailable" }
      end
      AdminDashboardSectionConfiguration.update(
        [{ id: "reports", visible: true }, { id: "highlights", visible: false }],
        actor: admin,
      )
      sign_in(admin)

      %w[unknown highlights disabled_support].each do |section_id|
        get "/admin/dashboard/sections/#{section_id}.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    ensure
      DiscoursePluginRegistry._raw_admin_dashboard_sections.reject! do |entry|
        entry[:value][:id] == "disabled_support"
      end
    end

    # parity: dashboard.api.denies-non-staff-users
    it "denies section data to non-staff users" do
      sign_in(user)

      get "/admin/dashboard/sections/highlights.json"

      expect(response.status).to eq(404)
      expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
    end
  end

  describe "#traffic_cards" do
    before do
      SiteSetting.use_legacy_pageviews = false
      configure_dashboard_sections(%w[traffic])
      sign_in(admin)
    end

    # parity: dashboard.traffic.cards.dates
    it "serves each permitted card for the requested dates" do
      country_code = "US"
      normalized_referrer = "sensitive-referrer.example"
      entry_url = "/sensitive-entry"
      event_date = Time.zone.local(2026, 5, 2, 12)

      2.times do
        Fabricate(
          :browser_pageview_event,
          country_code: country_code,
          normalized_referrer: normalized_referrer,
          created_at: event_date,
        )
      end

      rollup_range = {
        start_date: Date.iso8601("2026-05-01"),
        end_date: Date.iso8601("2026-05-03"),
      }
      BrowserPageviewCountryDailyRollup.aggregate(**rollup_range)
      BrowserPageviewReferrerDailyRollup.aggregate(**rollup_range)
      Fabricate(
        :browser_pageview_entry_url_daily_rollup,
        date: event_date.to_date,
        entry_url:,
        count: 2,
      )

      get "/admin/dashboard/sections/traffic/cards.json", params: rollup_range

      expect(response.status).to eq(200)
      cards = response.parsed_body
      expect(cards.keys).to contain_exactly("top_countries", "top_referrers", "top_entry_urls")
      expect(cards.dig("top_countries", "rows", 0, "country_code")).to eq(country_code)
      expect(cards.dig("top_referrers", "rows", 0, "normalized_referrer")).to eq(
        normalized_referrer,
      )
      expect(cards.dig("top_entry_urls", "rows", 0, "entry_url")).to eq(entry_url)
    end

    # parity: dashboard.traffic.cards.timeout
    it "returns the other cards when one report times out" do
      report = Report.new("top_entry_urls")
      report.error = :timeout
      Discourse.cache.clear
      allow(Report).to receive(:find).and_wrap_original do |original, type, opts|
        type == "top_entry_urls" ? report : original.call(type, opts)
      end

      get "/admin/dashboard/sections/traffic/cards.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(
        "top_entry_urls" => {
          "rows" => [],
          "error" => "timeout",
        },
        "top_referrers" => {
          "rows" => [],
          "error" => nil,
        },
        "top_countries" => {
          "rows" => [],
          "error" => nil,
        },
      )
    end

    # parity: dashboard.traffic.cards.hidden
    it "rejects hidden traffic and legacy pageviews" do
      SiteSetting.use_legacy_pageviews = true
      get "/admin/dashboard/sections/traffic/cards.json"
      expect(response.status).to eq(404)

      SiteSetting.use_legacy_pageviews = false
      configure_dashboard_sections(%w[highlights])
      get "/admin/dashboard/sections/traffic/cards.json"
      expect(response.status).to eq(404)
    end

    # parity: dashboard.traffic.cards.admin-only
    it "denies direct card requests to moderators" do
      sign_in(moderator)
      get "/admin/dashboard/sections/traffic/cards.json"
      expect(response.status).to eq(404)
    end
  end

  describe "#update_configuration" do
    # parity: dashboard.api.persists-configuration-returns-204
    it "persists the configuration and returns 204 for admins" do
      sign_in(admin)

      put "/admin/dashboard/configuration.json",
          params: {
            sections: [
              { id: "reports", visible: true },
              { id: "highlights", visible: true },
              { id: "traffic", visible: false },
              { id: "engagement", visible: false },
              { id: "search", visible: false },
            ],
          }

      expect(response.status).to eq(204)
      expect(AdminDashboardSectionConfiguration.visible_section_ids).to eq(
        %w[reports highlights system],
      )
    end

    # parity: dashboard.api.keeps-section-position-toggled-off
    it "keeps a section's position when it is toggled off" do
      sign_in(admin)

      put "/admin/dashboard/configuration.json",
          params: {
            sections: [
              { id: "highlights", visible: false },
              { id: "reports", visible: true },
              { id: "traffic", visible: true },
              { id: "engagement", visible: true },
            ],
          }

      expect(response.status).to eq(204)
      expect(AdminDashboardSectionConfiguration.sections.first).to eq(
        { id: "highlights", visible: false },
      )
    end

    # parity: dashboard.api.drops-unknown-section-ids-silently
    it "drops unknown section ids silently" do
      sign_in(admin)

      put "/admin/dashboard/configuration.json",
          params: {
            sections: [{ id: "frobnitz", visible: true }, { id: "highlights", visible: true }],
          }

      expect(response.status).to eq(204)
      expect(AdminDashboardSectionConfiguration.sections.map { |s| s[:id] }).to match_array(
        %w[highlights reports traffic engagement search system],
      )
    end

    # parity: dashboard.api.coerces-non-boolean-visible-values
    it "coerces non-boolean visible values" do
      sign_in(admin)

      put "/admin/dashboard/configuration.json",
          params: {
            sections: [
              { id: "highlights", visible: "true" },
              { id: "reports", visible: "false" },
              { id: "engagement", visible: "1" },
              { id: "traffic", visible: "0" },
              { id: "search", visible: "false" },
            ],
          }

      expect(AdminDashboardSectionConfiguration.visible_section_ids).to eq(
        %w[highlights engagement system],
      )
    end

    # parity: dashboard.api.returns-404-moderators
    it "returns 404 for moderators" do
      sign_in(moderator)

      put "/admin/dashboard/configuration.json",
          params: {
            sections: [{ id: "highlights", visible: true }],
          }

      expect(response.status).to eq(404)
    end

    # parity: dashboard.api.returns-404-anonymous-users
    it "returns 404 for anonymous users" do
      put "/admin/dashboard/configuration.json",
          params: {
            sections: [{ id: "highlights", visible: true }],
          }

      expect(response.status).to eq(404)
    end

    # parity: dashboard.api.reflects-new-configuration-moderators-subsequent
    it "reflects the new configuration for moderators on a subsequent GET" do
      sign_in(admin)

      put "/admin/dashboard/configuration.json",
          params: {
            sections: [
              { id: "highlights", visible: true },
              { id: "reports", visible: false },
              { id: "traffic", visible: false },
              { id: "engagement", visible: false },
              { id: "search", visible: false },
            ],
          }

      sign_in(moderator)

      get "/admin/dashboard.json"

      ids = response.parsed_body["sections"].map { |s| s["id"] }
      expect(ids).to eq(%w[highlights system])
    end
  end

  describe "#update_section_settings" do
    fab!(:category)
    fab!(:category_2, :category)
    fab!(:category_3, :category)

    after do
      DiscoursePluginRegistry._raw_admin_dashboard_sections.reject! do |entry|
        entry[:value][:id] == "support"
      end
    end

    # parity: dashboard.api.persists-selected-category-ids-returns
    it "persists the selected category ids and returns 204 for admins" do
      sign_in(admin)

      put "/admin/dashboard/sections/engagement/settings/activity_by_category.json",
          params: {
            category_ids: [category_3.id, category.id, category_2.id],
          }

      expect(response.status).to eq(204)
      expect(AdminDashboardSectionConfiguration.settings_for("engagement")).to eq(
        {
          "activity_by_category" => {
            "category_ids" => [category_3.id, category.id, category_2.id],
          },
        },
      )
    end

    # parity: dashboard.api.returns-400-more-than-ten
    it "returns 400 when more than ten categories are given" do
      sign_in(admin)

      put "/admin/dashboard/sections/engagement/settings/activity_by_category.json",
          params: {
            category_ids: (1..11).to_a,
          }

      expect(response.status).to eq(400)
      expect(AdminDashboardSectionConfiguration.settings_for("engagement")).to eq({})
    end

    # parity: dashboard.api.persists-selected-category-ids-returns-2
    it "persists the selected category ids and returns 204 for whos_posting" do
      sign_in(admin)

      put "/admin/dashboard/sections/engagement/settings/whos_posting.json",
          params: {
            category_ids: [category_3.id, category.id, category_2.id],
          }

      expect(response.status).to eq(204)
      expect(AdminDashboardSectionConfiguration.settings_for("engagement")).to eq(
        { "whos_posting" => { "category_ids" => [category_3.id, category.id, category_2.id] } },
      )
    end

    # parity: dashboard.api.returns-400-more-than-ten-2
    it "returns 400 when more than ten categories are given for whos_posting" do
      sign_in(admin)

      put "/admin/dashboard/sections/engagement/settings/whos_posting.json",
          params: {
            category_ids: (1..11).to_a,
          }

      expect(response.status).to eq(400)
      expect(AdminDashboardSectionConfiguration.settings_for("engagement")).to eq({})
    end

    # parity: dashboard.api.returns-400-category-given-id
    it "returns 400 when a category with the given id does not exist" do
      sign_in(admin)

      put "/admin/dashboard/sections/engagement/settings/activity_by_category.json",
          params: {
            category_ids: [category.id, Category.maximum(:id) + 1],
          }

      expect(response.status).to eq(400)
      expect(AdminDashboardSectionConfiguration.settings_for("engagement")).to eq({})
    end

    # parity: dashboard.api.returns-400-unknown-section-id
    it "returns 400 for an unknown section id" do
      sign_in(admin)

      put "/admin/dashboard/sections/frobnitz/settings/activity_by_category.json",
          params: {
            category_ids: [1],
          }

      expect(response.status).to eq(400)
    end

    # parity: dashboard.api.returns-400-known-section-not
    it "returns 400 for a known section that does not support this setting" do
      sign_in(admin)

      put "/admin/dashboard/sections/traffic/settings/activity_by_category.json",
          params: {
            category_ids: [1],
          }

      expect(response.status).to eq(400)
      expect(AdminDashboardSectionConfiguration.settings_for("traffic")).to eq({})
    end

    # parity: dashboard.api.returns-400-unknown-setting-key
    it "returns 400 for an unknown setting key" do
      sign_in(admin)

      put "/admin/dashboard/sections/engagement/settings/not_a_real_setting.json",
          params: {
            category_ids: [1],
          }

      expect(response.status).to eq(400)
    end

    # parity: dashboard.api.returns-404-moderators-2
    it "returns 404 for moderators" do
      sign_in(moderator)

      put "/admin/dashboard/sections/engagement/settings/activity_by_category.json",
          params: {
            category_ids: [1],
          }

      expect(response.status).to eq(404)
    end

    # parity: dashboard.api.returns-404-anonymous-users-2
    it "returns 404 for anonymous users" do
      put "/admin/dashboard/sections/engagement/settings/activity_by_category.json",
          params: {
            category_ids: [1],
          }

      expect(response.status).to eq(404)
    end

    # parity: dashboard.api.resolves-plugin-registered-setting-permit
    it "resolves a plugin-registered setting's permit shape and persists it" do
      plugin = Plugin::Instance.new
      fake_setting =
        Class.new do
          def self.permit
            [:category_id]
          end

          def self.validate(attrs)
            { "category_id" => attrs[:category_id].to_i }
          end
        end
      plugin.register_admin_dashboard_section(
        id: "support",
        enabled: -> { true },
        settings: {
          "category_id" => fake_setting,
        },
      ) { {} }
      sign_in(admin)

      put "/admin/dashboard/sections/support/settings/category_id.json",
          params: {
            category_id: category.id,
          }

      expect(response.status).to eq(204)
      expect(AdminDashboardSectionConfiguration.settings_for("support")).to eq(
        { "category_id" => { "category_id" => category.id } },
      )
    end
  end

  describe "#problems" do
    before { ProblemCheck.stubs(:realtime).returns(stub(run_all: [])) }

    context "when logged in as an admin" do
      before { sign_in(admin) }

      context "when there are no problems" do
        # parity: dashboard.api.returns-empty-array
        it "returns an empty array" do
          post "/admin/dashboard/problems.json"

          expect(response.status).to eq(200)
          json = response.parsed_body
          expect(json["problems"].size).to eq(0)
        end
      end

      context "when there are problems" do
        before do
          Fabricate(:admin_notice, subject: "problem", identifier: "foo")
          Fabricate(:admin_notice, subject: "problem", identifier: "bar")
        end

        # parity: dashboard.api.returns-array-strings
        it "returns an array of strings" do
          post "/admin/dashboard/problems.json"
          expect(response.status).to eq(200)
          json = response.parsed_body
          expect(json["problems"].size).to eq(2)
        end
      end
    end

    context "when logged in as a moderator" do
      before do
        sign_in(moderator)

        Fabricate(:admin_notice, subject: "problem", identifier: "foo")
        Fabricate(:admin_notice, subject: "problem", identifier: "bar")
      end

      # parity: dashboard.api.returns-list-problems
      it "returns a list of problems" do
        post "/admin/dashboard/problems.json"

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["problems"].size).to eq(2)
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      # parity: dashboard.api.denies-access-404-response-3
      it "denies access with a 404 response" do
        post "/admin/dashboard/problems.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end
  end

  describe "#new_features" do
    after { DiscourseUpdates.clean_state }

    before do
      UpcomingChanges.stubs(:permanent_upcoming_changes).returns([])
      UpcomingChanges.stubs(:whats_new_upcoming_changes).returns([])
    end

    context "when logged in as an admin" do
      before { sign_in(admin) }

      # parity: dashboard.api.empty-default
      it "is empty by default" do
        get "/admin/whats-new.json"
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["new_features"]).to eq([])
      end

      # parity: dashboard.api.fails-gracefully-invalid-json
      it "fails gracefully for invalid JSON" do
        Discourse.redis.set("new_features", "INVALID JSON")
        get "/admin/whats-new.json"
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["new_features"]).to eq([])
      end

      # parity: dashboard.api.includes-new-features-available
      it "includes new features when available" do
        populate_new_features

        get "/admin/whats-new.json"
        expect(response.status).to eq(200)
        json = response.parsed_body

        expect(json["new_features"].length).to eq(2)
        expect(json["new_features"][0]["emoji"]).to eq("🙈")
        expect(json["new_features"][0]["title"]).to eq("Fancy Legumes")
        expect(json["has_unseen_features"]).to eq(true)
      end

      # parity: dashboard.api.forcing-refresh-new-features-busting
      it "allows for forcing a refresh of new features, busting the cache" do
        populate_new_features

        get "/admin/whats-new.json"
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["new_features"].length).to eq(2)

        get "/admin/whats-new.json"
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["new_features"].length).to eq(2)

        DiscourseUpdates.stubs(:new_features_response_json).returns(
          [
            {
              "id" => "3",
              "emoji" => "🚀",
              "title" => "Space platform launched!",
              "description" => "Now to make it to the next planet unscathed...",
              "created_at" => 1.minute.ago,
            },
          ].to_json,
        )

        get "/admin/whats-new.json?force_refresh=true"
        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["new_features"].length).to eq(1)
        expect(json["new_features"][0]["id"]).to eq("3")
      end

      # parity: dashboard.api.passes-unseen-feature-state
      it "passes unseen feature state" do
        populate_new_features
        DiscourseUpdates.mark_new_features_as_seen(admin.id)

        get "/admin/whats-new.json"
        expect(response.status).to eq(200)
        json = response.parsed_body

        expect(json["has_unseen_features"]).to eq(false)
      end

      # parity: dashboard.api.sets-bumps-last-viewed-feature
      it "sets/bumps the last viewed feature date for the admin" do
        date1 = 30.minutes.ago
        date2 = 20.minutes.ago
        populate_new_features(date1, date2)

        expect(DiscourseUpdates.get_last_viewed_feature_date(admin.id)).to eq(nil)

        get "/admin/whats-new.json"
        expect(response.status).to eq(200)
        expect(DiscourseUpdates.get_last_viewed_feature_date(admin.id)).to be_within_one_second_of(
          date2,
        )

        date2 = 10.minutes.ago
        populate_new_features(date1, date2)

        get "/admin/whats-new.json"
        expect(response.status).to eq(200)
        expect(DiscourseUpdates.get_last_viewed_feature_date(admin.id)).to be_within_one_second_of(
          date2,
        )
      end

      # parity: dashboard.api.marks-new-features-seen
      it "marks new features as seen" do
        date1 = 30.minutes.ago
        date2 = 20.minutes.ago
        populate_new_features(date1, date2)

        expect(DiscourseUpdates.new_features_last_seen(admin.id)).to eq(nil)
        expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(true)

        get "/admin/whats-new.json"
        expect(response.status).to eq(200)

        expect(DiscourseUpdates.new_features_last_seen(admin.id)).not_to eq(nil)
        expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(false)

        expect(DiscourseUpdates.new_features_last_seen(moderator.id)).to eq(nil)
        expect(DiscourseUpdates.has_unseen_features?(moderator.id)).to eq(true)
      end

      # parity: dashboard.api.doesn-t-error-there-no
      it "doesn't error when there are no new features" do
        get "/admin/whats-new.json"
        expect(response.status).to eq(200)
      end

      context "when a permanent upcoming change exists and the feed is empty" do
        before do
          UpcomingChanges.stubs(:whats_new_upcoming_changes).returns(
            [
              {
                setting: :enable_upload_debug_mode,
                humanized_name: SiteSetting.humanized_names(:enable_upload_debug_mode),
                description: SiteSetting.description(:enable_upload_debug_mode),
                upcoming_change: {
                  learn_more_url: "https://meta.discourse.org/t/-/1234",
                  image: {
                    url:
                      "#{Discourse.base_url}/images/upcoming_changes/enable_upload_debug_mode.png",
                  },
                },
              },
            ],
          )
          UpcomingChanges.stubs(:image_exists?).returns(true)
          UpcomingChanges.stubs(:image_data).returns(
            {
              url: "#{Discourse.base_url}/images/upcoming_changes/enable_upload_debug_mode.png",
              width: 244,
              height: 66,
              file_path: file_from_fixtures("logo.png", "images").path,
            },
          )
        end

        # parity: dashboard.api.includes-permanent-upcoming-change-whats
        it "includes the permanent upcoming change in the whats-new payload" do
          freeze_time do
            UpcomingChangeEvent.create!(
              event_type: :status_changed,
              upcoming_change_name: "enable_upload_debug_mode",
              event_data: {
                new_value: "permanent",
              },
            )
            get "/admin/whats-new.json"
            expect(response.status).to eq(200)
            json = response.parsed_body
            feature =
              json["new_features"].find do |row|
                row["upcoming_change_setting_name"] == "enable_upload_debug_mode"
              end
            expect(feature).to be_present
            expect(feature["title"]).to eq(SiteSetting.humanized_names(:enable_upload_debug_mode))
            expect(feature["description"]).to eq(SiteSetting.description(:enable_upload_debug_mode))
            expect(feature["link"]).to eq("https://meta.discourse.org/t/-/1234")
            expect(feature["screenshot_url"]).to eq(
              "#{Discourse.base_url}/images/upcoming_changes/enable_upload_debug_mode.png",
            )
            expect(Time.parse(feature["created_at"])).to eq_time(Time.zone.now)
          end
        end
      end

      context "when upcoming changes reach Beta or Stable" do
        before do
          UpcomingChanges.unstub(:whats_new_upcoming_changes)
          mock_upcoming_change_metadata(
            enable_upload_debug_mode: {
              status: :beta,
            },
            enable_badges: {
              status: :stable,
            },
            enable_emoji: {
              status: :experimental,
            },
          )
          UpcomingChanges.clear_caches!
          freeze_time
        end

        after { UpcomingChanges.clear_caches! }

        # parity: dashboard.api.authored-beta-entry-once-generates
        it "shows the authored Beta entry once, generates the Stable entry, and omits Experimental" do
          UpcomingChangeEvent.create!(
            [
              {
                event_type: :status_changed,
                upcoming_change_name: "enable_upload_debug_mode",
                event_data: {
                  new_value: "beta",
                  whats_new_at: Time.current.iso8601(6),
                },
              },
              {
                event_type: :status_changed,
                upcoming_change_name: "enable_badges",
                event_data: {
                  new_value: "stable",
                  whats_new_at: Time.current.iso8601(6),
                },
              },
            ],
          )
          beta_feature = {
            title: "Upload debugging in Beta",
            created_at: 1.day.ago.iso8601,
            upcoming_change_setting_name: "enable_upload_debug_mode",
          }
          DiscourseUpdates.update_new_features(
            [
              beta_feature.merge(
                title: "Older upload debugging entry",
                created_at: 2.days.ago.iso8601,
              ),
              beta_feature,
              {
                title: "Badges update for a newer Discourse version",
                created_at: 1.hour.ago.iso8601,
                discourse_version: "9999.0.0",
                upcoming_change_setting_name: "enable_badges",
              },
              {
                title: "Experimental emoji update",
                created_at: 1.hour.ago.iso8601,
                upcoming_change_setting_name: "enable_emoji",
              },
            ].to_json,
          )

          get "/admin/whats-new.json"

          expect(response.status).to eq(200)
          features =
            response.parsed_body["new_features"].group_by do |row|
              row["upcoming_change_setting_name"]
            end
          expect(features["enable_upload_debug_mode"]).to eq([beta_feature.stringify_keys])
          expect(features["enable_badges"]).to contain_exactly(
            a_hash_including("title" => SiteSetting.humanized_names(:enable_badges)),
          )
          expect(features.keys).not_to include("enable_emoji")
        end

        # parity: dashboard.api.dates-generated-beta-entry-transition
        it "dates a generated Beta entry from its transition and marks it seen" do
          beta_at = 1.day.ago
          UpcomingChangeEvent.create!(
            event_type: :status_changed,
            upcoming_change_name: "enable_upload_debug_mode",
            event_data: {
              previous_value: "experimental",
              new_value: "beta",
              whats_new_at: beta_at.iso8601(6),
            },
            created_at: beta_at,
          )
          DiscourseUpdates.update_new_features("[]")

          get "/admin/whats-new.json"

          expect(response.status).to eq(200)
          feature =
            response.parsed_body["new_features"].find do |row|
              row["upcoming_change_setting_name"] == "enable_upload_debug_mode"
            end
          expect(feature["title"]).to eq(SiteSetting.humanized_names(:enable_upload_debug_mode))
          expect(Time.zone.parse(feature["created_at"])).to eq_time(beta_at)
          expect(response.parsed_body["has_unseen_features"]).to eq(true)
          expect(DiscourseUpdates.has_unseen_features?(admin.id)).to eq(false)
          expect(DiscourseUpdates.get_last_viewed_feature_date(admin.id)).to be_nil
        end
      end
    end

    context "when logged in as a moderator" do
      before { sign_in(moderator) }

      # parity: dashboard.api.includes-new-features-available-2
      it "includes new features when available" do
        populate_new_features

        get "/admin/whats-new.json"

        json = response.parsed_body

        expect(json["new_features"].length).to eq(2)
        expect(json["new_features"][0]["emoji"]).to eq("🙈")
        expect(json["new_features"][0]["title"]).to eq("Fancy Legumes")
        expect(json["has_unseen_features"]).to eq(true)
      end

      # parity: dashboard.api.doesn-t-set-last-viewed
      it "doesn't set last viewed feature date for moderators" do
        populate_new_features

        expect(DiscourseUpdates.get_last_viewed_feature_date(moderator.id)).to eq(nil)

        get "/admin/whats-new.json"
        expect(response.status).to eq(200)
        expect(DiscourseUpdates.get_last_viewed_feature_date(moderator.id)).to eq(nil)
      end
    end

    context "when logged in as a non-staff user" do
      before { sign_in(user) }

      # parity: dashboard.api.denies-access-404-response-4
      it "denies access with a 404 response" do
        get "/admin/whats-new.json"

        expect(response.status).to eq(404)
        expect(response.parsed_body["errors"]).to include(I18n.t("not_found"))
      end
    end
  end

  describe "#bulk_reports" do
    let(:fake_provider) do
      Class.new(AdminDashboard::Reports::SourceProvider) do
        def self.source_name = "fake_source"

        def self.fetch_many(identifiers, guardian:, filters: {})
          identifiers.each_with_object({}) do |id, h|
            h[id.to_s] = { id: id.to_s, filters: filters }
          end
        end
      end
    end

    let(:raising_provider) do
      Class.new(AdminDashboard::Reports::SourceProvider) do
        def self.source_name = "raising_source"

        def self.fetch_many(identifiers, guardian:, filters: {})
          identifiers.each_with_object({}) do |id, h|
            raise "boom" if id == "broken"
            h[id.to_s] = { id: id.to_s }
          end
        end
      end
    end

    let(:plugin) { Plugin::Instance.new }

    after do
      DiscoursePluginRegistry._raw_admin_dashboard_report_sources.reject! do |entry|
        entry[:value] == fake_provider || entry[:value] == raising_provider
      end
    end

    context "when not signed in" do
      # parity: dashboard.api.denies-access
      it "denies access" do
        post "/admin/dashboard/reports/bulk.json", params: { items: [] }
        expect(response.status).to eq(404)
      end
    end

    context "when signed in as a non-admin" do
      before { sign_in(user) }

      # parity: dashboard.api.denies-access-2
      it "denies access" do
        post "/admin/dashboard/reports/bulk.json", params: { items: [] }
        expect(response.status).to eq(404)
      end
    end

    context "when signed in as an admin" do
      before { sign_in(admin) }

      # parity: dashboard.api.returns-items-order-they-were
      it "returns items in the order they were requested" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)

        post "/admin/dashboard/reports/bulk.json",
             params: {
               items: [
                 { source: "fake_source", identifier: "a" },
                 { source: "fake_source", identifier: "b" },
                 { source: "fake_source", identifier: "c" },
               ],
             }

        expect(response.status).to eq(200)
        items = response.parsed_body["items"]
        expect(items.map { |i| i["identifier"] }).to eq(%w[a b c])
        expect(items.map { |i| i["source"] }).to eq(%w[fake_source fake_source fake_source])
      end

      # parity: dashboard.api.returns-each-requested-item-data
      it "returns each requested item's data, keyed by identifier" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)

        post "/admin/dashboard/reports/bulk.json",
             params: {
               items: [
                 { source: "fake_source", identifier: "a" },
                 { source: "fake_source", identifier: "b" },
               ],
             }

        expect(response.status).to eq(200)
        items = response.parsed_body["items"]
        expect(items.map { |i| [i["identifier"], i["data"]["id"]] }).to eq([%w[a a], %w[b b]])
      end

      it "is allowed in readonly mode" do
        Discourse.enable_readonly_mode
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)

        post "/admin/dashboard/reports/bulk.json",
             params: {
               items: [{ source: "fake_source", identifier: "a" }],
             }

        expect(response.status).to eq(200)
      ensure
        Discourse.disable_readonly_mode
      end

      # parity: dashboard.api.returns-data-nil-error-false
      it "returns data: nil, error: false for items whose source has no registered provider" do
        post "/admin/dashboard/reports/bulk.json",
             params: {
               items: [{ source: "totally_unregistered", identifier: "x" }],
             }

        expect(response.status).to eq(200)
        items = response.parsed_body["items"]
        expect(items.size).to eq(1)
        expect(items.first["data"]).to be_nil
        expect(items.first["error"]).to eq(false)
        expect(items.first["source"]).to eq("totally_unregistered")
      end

      # parity: dashboard.api.returns-error-true-item-whose
      it "returns error: true for an item whose provider raises, without affecting other items" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(raising_provider, plugin)

        post "/admin/dashboard/reports/bulk.json",
             params: {
               items: [
                 { source: "raising_source", identifier: "broken" },
                 { source: "raising_source", identifier: "ok" },
               ],
             }

        expect(response.status).to eq(200)
        items = response.parsed_body["items"].index_by { |item| item["identifier"] }
        expect(items["broken"]).to include("data" => nil, "error" => true)
        expect(items["ok"]).to include("data" => { "id" => "ok" }, "error" => false)
      end

      # parity: dashboard.api.returns-data-shaped-dashboard-filters
      it "returns data shaped by the dashboard filters" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)

        post "/admin/dashboard/reports/bulk.json",
             params: {
               items: [{ source: "fake_source", identifier: "x" }],
               filters: {
                 start_date: "2026-01-01",
                 end_date: "2026-01-31",
               },
             }

        expect(response.status).to eq(200)
        data = response.parsed_body["items"].first["data"]
        expect(data["filters"]).to include("start_date" => "2026-01-01", "end_date" => "2026-01-31")
      end

      # parity: dashboard.api.rejects-requests-more-than-admindashboardreport
      it "rejects requests with more than AdminDashboardReport::VISIBLE_CAP items" do
        items =
          (AdminDashboardReport::VISIBLE_CAP + 1).times.map do |i|
            { source: "x", identifier: i.to_s }
          end
        post "/admin/dashboard/reports/bulk.json", params: { items: items }
        expect(response.status).to eq(400)
      end

      # parity: dashboard.api.rejects-items-missing-source-identifier
      it "rejects items missing source or identifier" do
        post "/admin/dashboard/reports/bulk.json", params: { items: [{ source: "fake_source" }] }
        expect(response.status).to eq(400)
      end

      # parity: dashboard.api.rejects-requests-non-array-items
      it "rejects requests with a non-array items field" do
        post "/admin/dashboard/reports/bulk.json", params: { items: "not_an_array" }
        expect(response.status).to eq(400)
      end
    end
  end

  describe "#traffic" do
    let(:request_params) { { start_date: "2026-05-01", end_date: "2026-05-12" } }
    let(:series_colors) do
      {
        "logged_in_human_pageviews" => "#4B3CE0",
        "anonymous_human_pageviews" => "#9C8DEC",
        "likely_crawler_pageviews" => "#B3AAC9",
      }
    end

    before do
      freeze_time(Time.zone.local(2026, 5, 14, 12, 0, 0))
      SiteSetting.improved_crawler_detection = true
      SiteSetting.use_legacy_pageviews = false
      Discourse.stubs(:current_hostname).returns("test.localhost")
      DiscourseIpInfo.stubs(:get).returns(asn: 64_496, organization: "Example Network")
      DiscourseIpInfo
        .stubs(:get)
        .with("192.0.2.1", locale: anything, resolve_hostname: false)
        .returns(
          country_code: "US",
          country: "United States",
          asn: 64_496,
          organization: "Example Network",
        )
      DiscourseIpInfo
        .stubs(:get)
        .with("198.51.100.2", locale: anything, resolve_hostname: false)
        .returns(
          country_code: "GB",
          country: "United Kingdom",
          asn: 64_496,
          organization: "Example Network",
        )
    end

    context "with traffic in the selected date range" do
      fab!(:landing_pageview) do
        Fabricate(
          :browser_pageview_event,
          url: "https://test.localhost/landing/?source=newsletter#section",
          country_code: "US",
          asn: 64_496,
          ip_address: "192.0.2.1",
          user_agent: "Mozilla/5.0 AppleWebKit/537.36 Chrome/124.0.0.0 Safari/537.36",
          user_id: admin.id,
          session_id: "admin-session",
          normalized_referrer: "search.example/results?q=discourse",
          normalized_referrer_version: BrowserPageviewEventUrlNormalizer::REFERRER_VERSION,
          created_at: "2026-05-10 10:00:00",
        )
      end

      fab!(:latest_pageview) do
        Fabricate(
          :browser_pageview_event,
          url: "https://test.localhost/latest?page=2",
          country_code: "US",
          asn: 64_496,
          ip_address: "192.0.2.1",
          user_agent: "Mozilla/5.0 AppleWebKit/537.36 Chrome/124.0.0.0 Safari/537.36",
          user_id: admin.id,
          session_id: "admin-session",
          normalized_referrer: "test.localhost/landing",
          normalized_referrer_version: BrowserPageviewEventUrlNormalizer::REFERRER_VERSION,
          created_at: "2026-05-10 10:01:00",
        )
      end

      fab!(:top_pageview) do
        Fabricate(
          :browser_pageview_event,
          url: "/top",
          country_code: "GB",
          asn: 64_496,
          ip_address: "198.51.100.2",
          user_agent: "Mozilla/5.0 Firefox/126.0",
          session_id: "anonymous-session",
          created_at: "2026-05-11 10:00:00",
        )
      end

      fab!(:admin_session_engagement) do
        Fabricate(
          :browser_pageview_session_engagement,
          session_id: "admin-session",
          engaged_seconds: 60,
        )
      end

      fab!(:anonymous_session_engagement) do
        Fabricate(
          :browser_pageview_session_engagement,
          session_id: "anonymous-session",
          engaged_seconds: 0,
        )
      end

      before { sign_in(admin) }

      # parity: dashboard.api.summarizes-every-traffic-dimension-selected
      it "summarizes every traffic dimension for the selected dates" do
        get "/admin/dashboard/site-traffic-explorer.json", params: request_params

        expect(status: response.status, body: response.parsed_body).to eq(
          status: 200,
          body: {
            "partial_data" => nil,
            "summary" => {
              "pageviews" => 3,
              "distinct_sessions" => 2,
              "logged_in_share" => 67,
              "bounce_rate" => 50,
              "average_session_duration_seconds" => 30,
            },
            "series" => [
              {
                "date" => "2026-05-10",
                "pageviews" => 2,
                "logged_in_human_pageviews" => 2,
                "anonymous_human_pageviews" => 0,
                "likely_crawler_pageviews" => 0,
              },
              {
                "date" => "2026-05-11",
                "pageviews" => 1,
                "logged_in_human_pageviews" => 0,
                "anonymous_human_pageviews" => 1,
                "likely_crawler_pageviews" => 0,
              },
            ],
            "series_colors" => series_colors,
            "dimensions" => {
              "top_urls" => [
                { "value" => "/landing", "label" => "/landing", "pageviews" => 1 },
                { "value" => "/latest", "label" => "/latest", "pageviews" => 1 },
                { "value" => "/top", "label" => "/top", "pageviews" => 1 },
              ],
              "entry_urls" => [
                { "value" => "/landing", "label" => "/landing", "pageviews" => 1 },
                { "value" => "/top", "label" => "/top", "pageviews" => 1 },
              ],
              "referrers" => [
                { "value" => "", "label" => "Direct / unknown", "pageviews" => 1 },
                {
                  "value" => "search.example/results?q=discourse",
                  "label" => "search.example/results?q=discourse",
                  "pageviews" => 1,
                },
              ],
              "countries" => [
                { "value" => "US", "label" => "United States", "pageviews" => 2 },
                { "value" => "GB", "label" => "United Kingdom", "pageviews" => 1 },
              ],
              "networks" => [
                { "value" => "AS64496", "label" => "Example Network (AS64496)", "pageviews" => 3 },
              ],
              "browsers" => [
                { "value" => "chrome", "label" => "Google Chrome", "pageviews" => 2 },
                { "value" => "firefox", "label" => "Firefox", "pageviews" => 1 },
              ],
              "languages" => [{ "value" => "", "label" => "Unknown", "pageviews" => 3 }],
              "ip_addresses" => [
                { "value" => "192.0.2.1", "label" => "192.0.2.1", "pageviews" => 2 },
                { "value" => "198.51.100.2", "label" => "198.51.100.2", "pageviews" => 1 },
              ],
            },
          },
        )
      end

      # parity: dashboard.api.matches-any-selected-value-within
      it "matches any selected value within a dimension and every selected dimension" do
        referrers = ["search.example/results?q=discourse", ""]

        get "/admin/dashboard/site-traffic-explorer.json",
            params: request_params.merge(referrer: referrers)

        expect(response.parsed_body.slice("summary", "active_filters")).to eq(
          "summary" => {
            "pageviews" => 2,
            "distinct_sessions" => 2,
            "logged_in_share" => 50,
            "bounce_rate" => 50,
            "average_session_duration_seconds" => 30,
          },
          "active_filters" => [
            {
              "key" => "referrer",
              "value" => "search.example/results?q=discourse",
              "label" => "search.example/results?q=discourse",
            },
            { "key" => "referrer", "value" => "", "label" => "Direct / unknown" },
          ],
        )

        get "/admin/dashboard/site-traffic-explorer.json",
            params: request_params.merge(referrer: referrers, country: ["US"])

        expect(response.parsed_body.slice("summary", "active_filters")).to eq(
          "summary" => {
            "pageviews" => 1,
            "distinct_sessions" => 1,
            "logged_in_share" => 100,
            "bounce_rate" => 0,
            "average_session_duration_seconds" => 60,
          },
          "active_filters" => [
            {
              "key" => "referrer",
              "value" => "search.example/results?q=discourse",
              "label" => "search.example/results?q=discourse",
            },
            { "key" => "referrer", "value" => "", "label" => "Direct / unknown" },
            { "key" => "country", "value" => "US", "label" => "United States" },
          ],
        )
        expect(response.parsed_body.fetch("dimensions").slice("referrers", "countries")).to eq(
          "referrers" => [
            {
              "value" => "search.example/results?q=discourse",
              "label" => "search.example/results?q=discourse",
              "pageviews" => 1,
            },
          ],
          "countries" => [{ "value" => "US", "label" => "United States", "pageviews" => 1 }],
        )
      end

      # parity: dashboard.api.rejects-object-shaped-filter-values
      it "rejects object-shaped filter values" do
        get "/admin/dashboard/site-traffic-explorer.json",
            params: request_params.merge(country: { nested: "US" })

        expect(response.status).to eq(400)
      end

      # parity: dashboard.api.accepts-dimension-limit-rejects-one
      it "accepts the dimension limit and rejects one more filter value" do
        referrers = 50.times.map { |index| "referrer-#{index}.example" }

        get "/admin/dashboard/site-traffic-explorer.json",
            params: request_params.merge(referrer: referrers)

        expect(response.status).to eq(200)

        get "/admin/dashboard/site-traffic-explorer.json",
            params: request_params.merge(referrer: [*referrers, "one-too-many.example"])

        expect(response.status).to eq(400)
      end

      # parity: dashboard.api.treats-same-site-referrers-internal
      it "treats same-site referrers as internal navigation" do
        same_site_pageview =
          Fabricate(
            :browser_pageview_event,
            url: "https://test.localhost/same-site-full-load",
            normalized_referrer: "test.localhost/previous-page",
            session_id: "same-site-full-load",
            created_at: "2026-05-11 11:00:00",
          )

        get "/admin/dashboard/site-traffic-explorer.json", params: request_params

        dimensions = response.parsed_body.fetch("dimensions")
        top_url =
          dimensions
            .fetch("top_urls")
            .find { |row| row["value"] == same_site_pageview.normalized_url }
        entry_url =
          dimensions
            .fetch("entry_urls")
            .find { |row| row["value"] == same_site_pageview.normalized_url }
        referrer =
          dimensions
            .fetch("referrers")
            .find { |row| row["value"] == same_site_pageview.normalized_referrer }

        expect([response.status, top_url&.fetch("pageviews"), entry_url, referrer]).to eq(
          [200, 1, nil, nil],
        )
      end
    end

    context "when the selected date range exceeds retention" do
      # parity: dashboard.api.returns-partial-retained-results-available
      it "returns partial retained results and the available start date" do
        sign_in(admin)
        chrome = "Mozilla/5.0 AppleWebKit/537.36 Chrome/124.0.0.0 Safari/537.36"
        firefox = "Mozilla/5.0 Firefox/126.0"

        Fabricate(
          :browser_pageview_event,
          url: "/first-retained",
          country_code: "US",
          asn: 64_496,
          ip_address: "192.0.2.1",
          user_agent: chrome,
          session_id: "first-retained",
          created_at: "2026-02-15 09:00:00",
        )
        Fabricate(
          :browser_pageview_event,
          url: "/latest-retained",
          country_code: "GB",
          asn: 64_496,
          ip_address: "198.51.100.2",
          user_agent: firefox,
          session_id: "latest-retained",
          created_at: "2026-05-10 10:00:00",
        )

        get "/admin/dashboard/site-traffic-explorer.json",
            params: request_params.merge(start_date: "2026-01-01")

        expect(status: response.status, body: response.parsed_body).to eq(
          status: 200,
          body: {
            "partial_data" => {
              "reason" => "retention",
              "available_start_date" => "2026-02-14",
            },
            "summary" => {
              "pageviews" => 2,
              "distinct_sessions" => 2,
              "logged_in_share" => 0,
              "bounce_rate" => 100,
              "average_session_duration_seconds" => 0,
            },
            "series" => [
              {
                "date" => "2026-02-15",
                "pageviews" => 1,
                "logged_in_human_pageviews" => 0,
                "anonymous_human_pageviews" => 1,
                "likely_crawler_pageviews" => 0,
              },
              {
                "date" => "2026-05-10",
                "pageviews" => 1,
                "logged_in_human_pageviews" => 0,
                "anonymous_human_pageviews" => 1,
                "likely_crawler_pageviews" => 0,
              },
            ],
            "series_colors" => series_colors,
            "dimensions" => {
              "top_urls" => [
                { "value" => "/first-retained", "label" => "/first-retained", "pageviews" => 1 },
                { "value" => "/latest-retained", "label" => "/latest-retained", "pageviews" => 1 },
              ],
              "entry_urls" => [
                { "value" => "/first-retained", "label" => "/first-retained", "pageviews" => 1 },
                { "value" => "/latest-retained", "label" => "/latest-retained", "pageviews" => 1 },
              ],
              "referrers" => [{ "value" => "", "label" => "Direct / unknown", "pageviews" => 2 }],
              "countries" => [
                { "value" => "GB", "label" => "United Kingdom", "pageviews" => 1 },
                { "value" => "US", "label" => "United States", "pageviews" => 1 },
              ],
              "networks" => [
                { "value" => "AS64496", "label" => "Example Network (AS64496)", "pageviews" => 2 },
              ],
              "browsers" => [
                { "value" => "chrome", "label" => "Google Chrome", "pageviews" => 1 },
                { "value" => "firefox", "label" => "Firefox", "pageviews" => 1 },
              ],
              "languages" => [{ "value" => "", "label" => "Unknown", "pageviews" => 2 }],
              "ip_addresses" => [
                { "value" => "192.0.2.1", "label" => "192.0.2.1", "pageviews" => 1 },
                { "value" => "198.51.100.2", "label" => "198.51.100.2", "pageviews" => 1 },
              ],
            },
          },
        )
      end
    end

    context "when traffic reaches the configured pageview cap" do
      let(:created_at) { Time.zone.parse("2026-05-10 10:00:00") }
      let(:chrome) { "Mozilla/5.0 AppleWebKit/537.36 Chrome/124.0.0.0 Safari/537.36" }
      let(:event_attributes) do
        {
          country_code: "US",
          asn: 64_496,
          ip_address: "192.0.2.1",
          user_agent: chrome,
          created_at: created_at,
        }
      end
      let!(:oldest) do
        Fabricate(
          :browser_pageview_event,
          url: "/oldest-id",
          session_id: "oldest-id",
          **event_attributes,
        )
      end
      let!(:middle) do
        Fabricate(
          :browser_pageview_event,
          url: "/middle-id",
          session_id: "middle-id",
          **event_attributes,
        )
      end
      let!(:newest) do
        Fabricate(
          :browser_pageview_event,
          url: "/newest-id",
          session_id: "newest-id",
          **event_attributes,
        )
      end

      before do
        sign_in(admin)
        SiteSetting.site_traffic_explorer_event_limit = 2
      end

      # parity: dashboard.api.returns-no-more-than-configured
      it "returns no more than the configured pageview cap" do
        get "/admin/dashboard/site-traffic-explorer.json", params: request_params

        expect(status: response.status, body: response.parsed_body).to eq(
          status: 200,
          body: {
            "partial_data" => {
              "reason" => "pageview_limit",
              "pageview_limit" => 2,
              "pageview_limit_start_at" => "2026-05-10T10:00:00Z",
            },
            "summary" => {
              "pageviews" => 2,
              "distinct_sessions" => 2,
              "logged_in_share" => 0,
              "bounce_rate" => 100,
              "average_session_duration_seconds" => 0,
            },
            "series" => [
              {
                "date" => "2026-05-10",
                "pageviews" => 2,
                "logged_in_human_pageviews" => 0,
                "anonymous_human_pageviews" => 2,
                "likely_crawler_pageviews" => 0,
              },
            ],
            "series_colors" => series_colors,
            "dimensions" => {
              "top_urls" => [
                { "value" => middle.url, "label" => middle.url, "pageviews" => 1 },
                { "value" => newest.url, "label" => newest.url, "pageviews" => 1 },
              ],
              "entry_urls" => [
                { "value" => middle.url, "label" => middle.url, "pageviews" => 1 },
                { "value" => newest.url, "label" => newest.url, "pageviews" => 1 },
              ],
              "referrers" => [{ "value" => "", "label" => "Direct / unknown", "pageviews" => 2 }],
              "countries" => [{ "value" => "US", "label" => "United States", "pageviews" => 2 }],
              "networks" => [
                { "value" => "AS64496", "label" => "Example Network (AS64496)", "pageviews" => 2 },
              ],
              "browsers" => [{ "value" => "chrome", "label" => "Google Chrome", "pageviews" => 2 }],
              "languages" => [{ "value" => "", "label" => "Unknown", "pageviews" => 2 }],
              "ip_addresses" => [
                { "value" => "192.0.2.1", "label" => "192.0.2.1", "pageviews" => 2 },
              ],
            },
          },
        )
      end
    end

    context "when the selected date range exceeds retention and traffic reaches the cap" do
      let(:event_attributes) { { asn: 64_496 } }
      let!(:first_retained) do
        Fabricate(
          :browser_pageview_event,
          url: "/first-retained",
          country_code: "US",
          ip_address: "192.0.2.1",
          user_agent: "Mozilla/5.0 AppleWebKit/537.36 Chrome/124.0.0.0 Safari/537.36",
          session_id: "first-retained",
          created_at: "2026-02-15 09:00:00",
          **event_attributes,
        )
      end
      let!(:middle_retained) do
        Fabricate(
          :browser_pageview_event,
          url: "/middle-retained",
          country_code: "GB",
          ip_address: "198.51.100.2",
          user_agent: "Mozilla/5.0 Firefox/126.0",
          session_id: "middle-retained",
          created_at: "2026-05-10 10:00:00",
          **event_attributes,
        )
      end
      let!(:latest_retained) do
        Fabricate(
          :browser_pageview_event,
          url: "/latest-retained",
          country_code: "US",
          ip_address: "192.0.2.1",
          user_agent: "Mozilla/5.0 AppleWebKit/537.36 Chrome/124.0.0.0 Safari/537.36",
          session_id: "latest-retained",
          created_at: "2026-05-11 10:00:00",
          **event_attributes,
        )
      end

      # parity: dashboard.api.returns-both-partial-data-reasons
      it "returns both partial-data reasons" do
        sign_in(admin)
        SiteSetting.site_traffic_explorer_event_limit = 2

        get "/admin/dashboard/site-traffic-explorer.json",
            params: request_params.merge(start_date: "2026-01-01")

        expect(status: response.status, body: response.parsed_body).to eq(
          status: 200,
          body: {
            "partial_data" => {
              "reason" => "retention_and_pageview_limit",
              "available_start_date" => "2026-02-14",
              "pageview_limit" => 2,
              "pageview_limit_start_at" => "2026-05-10T10:00:00Z",
            },
            "summary" => {
              "pageviews" => 2,
              "distinct_sessions" => 2,
              "logged_in_share" => 0,
              "bounce_rate" => 100,
              "average_session_duration_seconds" => 0,
            },
            "series" => [
              {
                "date" => "2026-05-10",
                "pageviews" => 1,
                "logged_in_human_pageviews" => 0,
                "anonymous_human_pageviews" => 1,
                "likely_crawler_pageviews" => 0,
              },
              {
                "date" => "2026-05-11",
                "pageviews" => 1,
                "logged_in_human_pageviews" => 0,
                "anonymous_human_pageviews" => 1,
                "likely_crawler_pageviews" => 0,
              },
            ],
            "series_colors" => series_colors,
            "dimensions" => {
              "top_urls" => [
                {
                  "value" => latest_retained.url,
                  "label" => latest_retained.url,
                  "pageviews" => 1,
                },
                {
                  "value" => middle_retained.url,
                  "label" => middle_retained.url,
                  "pageviews" => 1,
                },
              ],
              "entry_urls" => [
                {
                  "value" => latest_retained.url,
                  "label" => latest_retained.url,
                  "pageviews" => 1,
                },
                {
                  "value" => middle_retained.url,
                  "label" => middle_retained.url,
                  "pageviews" => 1,
                },
              ],
              "referrers" => [{ "value" => "", "label" => "Direct / unknown", "pageviews" => 2 }],
              "countries" => [
                { "value" => "GB", "label" => "United Kingdom", "pageviews" => 1 },
                { "value" => "US", "label" => "United States", "pageviews" => 1 },
              ],
              "networks" => [
                { "value" => "AS64496", "label" => "Example Network (AS64496)", "pageviews" => 2 },
              ],
              "browsers" => [
                { "value" => "chrome", "label" => "Google Chrome", "pageviews" => 1 },
                { "value" => "firefox", "label" => "Firefox", "pageviews" => 1 },
              ],
              "languages" => [{ "value" => "", "label" => "Unknown", "pageviews" => 2 }],
              "ip_addresses" => [
                { "value" => "192.0.2.1", "label" => "192.0.2.1", "pageviews" => 1 },
                { "value" => "198.51.100.2", "label" => "198.51.100.2", "pageviews" => 1 },
              ],
            },
          },
        )
      end
    end

    # parity: dashboard.api.returns-service-unavailable-response-traffic
    it "returns a service unavailable response when the traffic query times out" do
      sign_in(admin)
      DB.stubs(:query_hash).raises(ActiveRecord::QueryCanceled, "statement timeout")

      get "/admin/dashboard/site-traffic-explorer.json", params: request_params

      expect(status: response.status, body: response.parsed_body).to eq(
        status: 503,
        body: {
          "error_type" => "traffic_query_timeout",
        },
      )
    end

    # parity: dashboard.api.not-allow-moderators-read-traffic
    it "does not allow moderators to read traffic details" do
      sign_in(moderator)

      get "/admin/dashboard/site-traffic-explorer.json", params: request_params

      expect(status: response.status, body: response.parsed_body).to eq(
        status: 404,
        body: {
          "errors" => ["The requested URL or resource could not be found."],
          "error_type" => "not_found",
        },
      )
    end

    # parity: dashboard.api.not-allow-regular-users-read
    it "does not allow regular users to read traffic details" do
      sign_in(user)

      get "/admin/dashboard/site-traffic-explorer.json", params: request_params

      expect(status: response.status, body: response.parsed_body).to eq(
        status: 404,
        body: {
          "errors" => ["The requested URL or resource could not be found."],
          "error_type" => "not_found",
        },
      )
    end

    # parity: dashboard.api.not-allow-anonymous-users-read
    it "does not allow anonymous users to read traffic details" do
      get "/admin/dashboard/site-traffic-explorer.json", params: request_params

      expect(status: response.status, body: response.parsed_body).to eq(
        status: 404,
        body: {
          "errors" => ["The requested URL or resource could not be found."],
          "error_type" => "not_found",
        },
      )
    end
  end

  describe "#available_reports" do
    before { AdminDashboardReport.delete_all }

    let(:fake_provider) do
      Class.new(AdminDashboard::Reports::SourceProvider) do
        def self.source_name = "a_fake_source"
        def self.label = "Fake"

        def self.universe
          [%w[banana Banana], %w[date Date], %w[fig Fig]].map do |id, fruit|
            AdminDashboard::Reports::ResolvedReport.new(
              source: source_name,
              identifier: id,
              title: "Zfruit #{fruit}",
              description: "Desc #{id}",
              label: label,
              url: "/fake/#{id}",
            )
          end
        end

        def self.list_all(search: nil, after: nil, limit: nil)
          items = universe
          if search.present?
            items = items.select { |item| item.title.downcase.include?(search.downcase) }
          end
          seek(items, after: after, limit: limit)
        end

        def self.resolve_many(identifiers, guardian:)
          universe
            .select { |item| identifiers.map(&:to_s).include?(item.identifier) }
            .index_by(&:identifier)
        end
      end
    end

    let(:alt_provider) do
      Class.new(AdminDashboard::Reports::SourceProvider) do
        def self.source_name = "b_alt_source"
        def self.label = "Alt"

        def self.universe
          [%w[apple Apple], %w[cherry Cherry], %w[egg Egg]].map do |id, fruit|
            AdminDashboard::Reports::ResolvedReport.new(
              source: source_name,
              identifier: id,
              title: "Zfruit #{fruit}",
              description: nil,
              label: label,
              url: nil,
            )
          end
        end

        def self.list_all(search: nil, after: nil, limit: nil)
          items = universe
          if search.present?
            items = items.select { |item| item.title.downcase.include?(search.downcase) }
          end
          seek(items, after: after, limit: limit)
        end

        def self.resolve_many(_identifiers, guardian:)
          {}
        end
      end
    end

    let(:wide_provider) do
      Class.new(AdminDashboard::Reports::SourceProvider) do
        def self.source_name = "c_wide_source"
        def self.label = "Wide"

        def self.universe
          (1..40).map do |index|
            padded = format("%02d", index)
            AdminDashboard::Reports::ResolvedReport.new(
              source: source_name,
              identifier: "row_#{padded}",
              title: "Widerow #{padded}",
              description: nil,
              label: label,
              url: nil,
            )
          end
        end

        def self.list_all(search: nil, after: nil, limit: nil)
          items = universe
          if search.present?
            items = items.select { |item| item.title.downcase.include?(search.downcase) }
          end
          seek(items, after: after, limit: limit)
        end

        def self.resolve_many(_identifiers, guardian:)
          {}
        end
      end
    end

    let(:plugin) { Plugin::Instance.new }

    after do
      DiscoursePluginRegistry._raw_admin_dashboard_report_sources.reject! do |entry|
        [fake_provider, alt_provider, wide_provider].include?(entry[:value])
      end
    end

    context "when not signed in" do
      # parity: dashboard.api.denies-access-3
      it "denies access" do
        get "/admin/dashboard/reports/available.json"
        expect(response.status).to eq(404)
      end
    end

    context "when signed in as a moderator" do
      before { sign_in(Fabricate(:moderator)) }

      # parity: dashboard.api.denies-access-4
      it "denies access" do
        get "/admin/dashboard/reports/available.json"
        expect(response.status).to eq(404)
      end
    end

    context "when signed in as an admin" do
      before { sign_in(admin) }

      # parity: dashboard.api.returns-enabled-available-providers
      it "returns enabled, available, and providers" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)
        AdminDashboardReport.create!(source: "a_fake_source", identifier: "banana", position: 0)

        get "/admin/dashboard/reports/available.json", params: { search: "Zfruit" }
        expect(response.status).to eq(200)

        body = response.parsed_body
        expect(body["providers"].map { |provider| provider["source"] }).to include("a_fake_source")
        fake_summary = body["providers"].find { |provider| provider["source"] == "a_fake_source" }
        expect(fake_summary["label"]).to eq("Fake")

        expect(body["enabled"].map { |item| item["identifier"] }).to eq(["banana"])
        expect(body["enabled"].first["label"]).to eq("Fake")

        fake_available = body["available"].select { |item| item["source"] == "a_fake_source" }
        expect(fake_available.map { |item| item["identifier"] }).to contain_exactly(
          "banana",
          "date",
          "fig",
        )
      end

      # parity: dashboard.api.includes-already-enabled-identifiers-available
      it "includes already-enabled identifiers in the available list" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)
        AdminDashboardReport.create!(source: "a_fake_source", identifier: "banana", position: 0)
        AdminDashboardReport.create!(source: "a_fake_source", identifier: "date", position: 1)

        get "/admin/dashboard/reports/available.json", params: { search: "Zfruit" }
        body = response.parsed_body
        fake_available = body["available"].select { |item| item["source"] == "a_fake_source" }
        expect(fake_available.map { |item| item["identifier"] }).to contain_exactly(
          "banana",
          "date",
          "fig",
        )
      end

      # parity: dashboard.api.interleaves-providers-alphabetically-title-rather
      it "interleaves providers alphabetically by title rather than grouping them" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)
        DiscoursePluginRegistry.register_admin_dashboard_report_source(alt_provider, plugin)

        get "/admin/dashboard/reports/available.json", params: { search: "Zfruit" }
        body = response.parsed_body

        expect(body["available"].map { |item| item["identifier"] }).to eq(
          %w[apple banana cherry date egg fig],
        )
        expect(body["available"].map { |item| item["source"] }).to eq(
          %w[b_alt_source a_fake_source b_alt_source a_fake_source b_alt_source a_fake_source],
        )
      end

      # parity: dashboard.api.paginates-30-items-per-response
      it "paginates 30 items per response and emits a cursor when more exist" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(wide_provider, plugin)

        get "/admin/dashboard/reports/available.json", params: { search: "Widerow" }
        expect(response.status).to eq(200)

        body = response.parsed_body
        wide = body["available"].select { |item| item["source"] == "c_wide_source" }
        expect(wide.size).to eq(AdminDashboard::Reports::Listing::PAGE_SIZE)
        expect(wide.first["identifier"]).to eq("row_01")
        expect(body["has_more"]).to eq(true)
        expect(body["cursor"]).to eq("title" => "Widerow 30", "key" => "c_wide_source:row_30")
      end

      # parity: dashboard.api.returns-next-batch-cursor-previous
      it "returns the next batch when the cursor from a previous response is sent back" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(wide_provider, plugin)

        get "/admin/dashboard/reports/available.json",
            params: {
              search: "Widerow",
              cursor: {
                title: "Widerow 30",
                key: "c_wide_source:row_30",
              },
            }
        body = response.parsed_body
        wide = body["available"].select { |item| item["source"] == "c_wide_source" }

        expect(wide.map { |item| item["identifier"] }).to eq(
          (31..40).map { |number| "row_#{number}" },
        )
        expect(body["has_more"]).to eq(false)
        expect(body["cursor"]).to be_nil
      end

      # parity: dashboard.api.treats-malformed-cursor-first-page
      it "treats a malformed cursor as the first page" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(wide_provider, plugin)

        get "/admin/dashboard/reports/available.json",
            params: {
              search: "Widerow",
              cursor: "garbage",
            }
        body = response.parsed_body

        expect(body["available"].first["identifier"]).to eq("row_01")
        expect(body["has_more"]).to eq(true)
      end

      # parity: dashboard.api.filters-search-param
      it "filters by the search param" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)

        get "/admin/dashboard/reports/available.json", params: { search: "Zfruit ba" }
        body = response.parsed_body
        fake_available = body["available"].select { |item| item["source"] == "a_fake_source" }
        expect(fake_available.map { |item| item["identifier"] }).to eq(["banana"])
      end
    end
  end

  describe "#update_reports_section" do
    before { AdminDashboardReport.delete_all }

    let(:fake_provider) do
      Class.new(AdminDashboard::Reports::SourceProvider) do
        def self.source_name = "fake_source"
        def self.label = "Fake"

        def self.accessible_ids(identifiers, guardian:)
          identifiers.map(&:to_s).reject { |id| id == "forbidden" }.to_set
        end
      end
    end

    let(:plugin) { Plugin::Instance.new }

    after do
      DiscoursePluginRegistry._raw_admin_dashboard_report_sources.reject! do |entry|
        entry[:value] == fake_provider
      end
    end

    context "when not signed in" do
      # parity: dashboard.api.denies-access-5
      it "denies access" do
        put "/admin/dashboard/reports/layout.json", params: { items: [] }
        expect(response.status).to eq(404)
      end
    end

    context "when signed in as a moderator" do
      before { sign_in(Fabricate(:moderator)) }

      # parity: dashboard.api.denies-access-6
      it "denies access" do
        put "/admin/dashboard/reports/layout.json", params: { items: [] }
        expect(response.status).to eq(404)
      end
    end

    context "when signed in as an admin" do
      before { sign_in(admin) }

      # parity: dashboard.api.replaces-current-layout-supplied-items
      it "replaces the current layout with the supplied items in order" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)
        AdminDashboardReport.create!(source: "fake_source", identifier: "old", position: 0)

        put "/admin/dashboard/reports/layout.json",
            params: {
              items: [
                { source: "fake_source", identifier: "new_a" },
                { source: "fake_source", identifier: "new_b" },
              ],
            }

        expect(response.status).to eq(204)
        rows = AdminDashboardReport.order(:position).pluck(:identifier, :position)
        expect(rows).to eq([["new_a", 0], ["new_b", 1]])
      end

      # parity: dashboard.api.persists-row-count-column-span
      it "persists the row count and column span supplied per item, defaulting to 1 when omitted" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)

        put "/admin/dashboard/reports/layout.json",
            params: {
              items: [
                { source: "fake_source", identifier: "a", rows: 3, cols: 2 },
                { source: "fake_source", identifier: "b" },
              ],
            }

        expect(response.status).to eq(204)
        rows = AdminDashboardReport.order(:position).pluck(:identifier, :rows, :cols)
        expect(rows).to eq([["a", 3, 2], ["b", 1, 1]])
      end

      # parity: dashboard.api.uses-explicit-dimensions-reset-existing
      it "uses explicit dimensions to reset an existing report to its default size" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)
        Fabricate(:tall_admin_dashboard_report, source: "fake_source", identifier: "a")

        put "/admin/dashboard/reports/layout.json",
            params: {
              items: [{ source: "fake_source", identifier: "a", rows: 1, cols: 1 }],
            }

        expect(response.status).to eq(204)
        expect(AdminDashboardReport.pluck(:rows, :cols)).to eq([[1, 1]])
      end

      # parity: dashboard.api.keeps-omitted-dimension-resizing-existing
      it "keeps the omitted dimension when resizing an existing report" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)
        Fabricate(:tall_admin_dashboard_report, source: "fake_source", identifier: "a")

        put "/admin/dashboard/reports/layout.json",
            params: {
              items: [{ source: "fake_source", identifier: "a", rows: 2 }],
            }

        expect(response.status).to eq(204)
        expect(AdminDashboardReport.pluck(:rows, :cols)).to eq([[2, 2]])
      end

      # parity: dashboard.api.rejects-invalid-size-formed-explicit
      it "rejects an invalid size formed by an explicit column span and retained rows" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)
        Fabricate(:tall_admin_dashboard_report, source: "fake_source", identifier: "a")

        put "/admin/dashboard/reports/layout.json",
            params: {
              items: [{ source: "fake_source", identifier: "a", cols: 1 }],
            }

        expect(response.status).to eq(400)
        expect(AdminDashboardReport.pluck(:rows, :cols)).to eq([[3, 2]])
      end

      # parity: dashboard.api.defaults-new-report-size-another
      it "defaults a new report's size when another source has the same identifier" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)
        Fabricate(:tall_admin_dashboard_report)

        put "/admin/dashboard/reports/layout.json",
            params: {
              items: [
                { source: "core_report", identifier: "signups" },
                { source: "fake_source", identifier: "signups" },
              ],
            }

        expect(response.status).to eq(204)
        expect(AdminDashboardReport.order(:position).pluck(:source, :rows, :cols)).to eq(
          [["core_report", 3, 2], ["fake_source", 1, 1]],
        )
      end

      # parity: dashboard.api.persists-single-row-card-spans
      it "persists a single-row card that spans the full width" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)

        put "/admin/dashboard/reports/layout.json",
            params: {
              items: [{ source: "fake_source", identifier: "a", rows: 1, cols: 2 }],
            }

        expect(response.status).to eq(204)
        record = AdminDashboardReport.find_by(identifier: "a")
        expect(record.rows).to eq(1)
        expect(record.cols).to eq(2)
      end

      # parity: dashboard.api.rejects-item-out-range-row
      it "rejects an item with an out-of-range row count" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)

        put "/admin/dashboard/reports/layout.json",
            params: {
              items: [
                {
                  source: "fake_source",
                  identifier: "a",
                  rows: AdminDashboardReport::MAX_ROWS + 1,
                },
              ],
            }

        expect(response.status).to eq(400)
      end

      # parity: dashboard.api.rejects-item-out-range-column
      it "rejects an item with an out-of-range column count" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)

        put "/admin/dashboard/reports/layout.json",
            params: {
              items: [
                {
                  source: "fake_source",
                  identifier: "a",
                  cols: AdminDashboardReport::MAX_COLS + 1,
                },
              ],
            }

        expect(response.status).to eq(400)
      end

      # parity: dashboard.api.rejects-multi-row-item-not
      it "rejects a multi-row item that does not span the full width" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)

        put "/admin/dashboard/reports/layout.json",
            params: {
              items: [{ source: "fake_source", identifier: "a", rows: 2, cols: 1 }],
            }

        expect(response.status).to eq(400)
      end

      # parity: dashboard.api.accepts-empty-layout-removes-everything
      it "accepts an empty layout (removes everything)" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)
        AdminDashboardReport.create!(source: "fake_source", identifier: "y", position: 0)

        put "/admin/dashboard/reports/layout.json", params: { items: [] }
        expect(response.status).to eq(204)
        expect(AdminDashboardReport.count).to eq(0)
      end

      # parity: dashboard.api.rejects-more-than-visible-cap
      it "rejects more than VISIBLE_CAP items" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)
        items =
          (AdminDashboardReport::VISIBLE_CAP + 1).times.map do |i|
            { source: "fake_source", identifier: "id#{i}" }
          end
        put "/admin/dashboard/reports/layout.json", params: { items: items }
        expect(response.status).to eq(400)
      end

      # parity: dashboard.api.rejects-items-missing-source-identifier-2
      it "rejects items missing source or identifier" do
        put "/admin/dashboard/reports/layout.json", params: { items: [{ source: "fake_source" }] }
        expect(response.status).to eq(400)
      end

      # parity: dashboard.api.rejects-non-array-items-field
      it "rejects a non-array items field" do
        put "/admin/dashboard/reports/layout.json", params: { items: "not_an_array" }
        expect(response.status).to eq(400)
      end

      # parity: dashboard.api.rejects-items-whose-source-has
      it "rejects items whose source has no registered provider" do
        put "/admin/dashboard/reports/layout.json",
            params: {
              items: [{ source: "totally_unregistered", identifier: "x" }],
            }
        expect(response.status).to eq(400)
      end

      # parity: dashboard.api.rejects-items-guardian-cannot-access
      it "rejects items the guardian cannot access" do
        DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin)

        put "/admin/dashboard/reports/layout.json",
            params: {
              items: [{ source: "fake_source", identifier: "forbidden" }],
            }

        expect(response.status).to eq(403)
        expect(AdminDashboardReport.count).to eq(0)
      end
    end
  end

  describe "#mount_report and #unmount_report" do
    before { AdminDashboardReport.delete_all }

    let(:fake_provider) do
      Class.new(AdminDashboard::Reports::SourceProvider) do
        def self.source_name = "fake_source"
        def self.label = "Fake"

        def self.accessible_ids(identifiers, guardian:)
          identifiers.map(&:to_s).reject { |id| id == "forbidden" }.to_set
        end
      end
    end

    let(:plugin) { Plugin::Instance.new }

    before { DiscoursePluginRegistry.register_admin_dashboard_report_source(fake_provider, plugin) }

    after do
      DiscoursePluginRegistry._raw_admin_dashboard_report_sources.reject! do |entry|
        entry[:value] == fake_provider
      end
    end

    context "when not signed in" do
      # parity: dashboard.api.denies-access-7
      it "denies access" do
        post "/admin/dashboard/reports/mount.json",
             params: {
               source: "fake_source",
               identifier: "a",
             }
        expect(response.status).to eq(404)

        delete "/admin/dashboard/reports/mount.json",
               params: {
                 source: "fake_source",
                 identifier: "a",
               }
        expect(response.status).to eq(404)
      end
    end

    context "when signed in as a moderator" do
      before { sign_in(moderator) }

      # parity: dashboard.api.denies-access-8
      it "denies access" do
        post "/admin/dashboard/reports/mount.json",
             params: {
               source: "fake_source",
               identifier: "a",
             }
        expect(response.status).to eq(404)

        delete "/admin/dashboard/reports/mount.json",
               params: {
                 source: "fake_source",
                 identifier: "a",
               }
        expect(response.status).to eq(404)
      end
    end

    context "when signed in as an admin" do
      before { sign_in(admin) }

      # parity: dashboard.api.appends-report-after-existing-layout
      it "appends the report after the existing layout" do
        AdminDashboardReport.create!(source: "fake_source", identifier: "old", position: 4)

        post "/admin/dashboard/reports/mount.json",
             params: {
               source: "fake_source",
               identifier: "new",
             }

        expect(response.status).to eq(201)
        expect(response.parsed_body).to include("source" => "fake_source", "identifier" => "new")
        expect(AdminDashboardReport.order(:position).pluck(:identifier)).to eq(%w[old new])
      end

      # parity: dashboard.api.no-op-report-already-mounted
      it "is a no-op when the report is already mounted" do
        AdminDashboardReport.create!(source: "fake_source", identifier: "a", position: 0)

        post "/admin/dashboard/reports/mount.json",
             params: {
               source: "fake_source",
               identifier: "a",
             }

        expect(response.status).to eq(201)
        expect(AdminDashboardReport.count).to eq(1)
      end

      # parity: dashboard.api.rejects-report-guardian-cannot-access
      it "rejects a report the guardian cannot access" do
        post "/admin/dashboard/reports/mount.json",
             params: {
               source: "fake_source",
               identifier: "forbidden",
             }

        expect(response.status).to eq(403)
        expect(AdminDashboardReport.count).to eq(0)
      end

      # parity: dashboard.api.rejects-source-no-registered-provider
      it "rejects a source with no registered provider" do
        post "/admin/dashboard/reports/mount.json",
             params: {
               source: "totally_unregistered",
               identifier: "a",
             }

        expect(response.status).to eq(400)
      end

      # parity: dashboard.api.rejects-missing-identifier
      it "rejects a missing identifier" do
        post "/admin/dashboard/reports/mount.json", params: { source: "fake_source" }

        expect(response.status).to eq(400)
      end

      # parity: dashboard.api.refuses-exceed-visible-cap
      it "refuses to exceed VISIBLE_CAP" do
        AdminDashboardReport::VISIBLE_CAP.times do |i|
          AdminDashboardReport.create!(source: "fake_source", identifier: "id#{i}", position: i)
        end

        post "/admin/dashboard/reports/mount.json",
             params: {
               source: "fake_source",
               identifier: "one_too_many",
             }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"].first).to eq(
          I18n.t("dashboard.reports.cap_reached", max: AdminDashboardReport::VISIBLE_CAP),
        )
        expect(AdminDashboardReport.count).to eq(AdminDashboardReport::VISIBLE_CAP)
      end

      # parity: dashboard.api.removes-only-named-report
      it "removes only the named report" do
        AdminDashboardReport.create!(source: "fake_source", identifier: "a", position: 0)
        AdminDashboardReport.create!(source: "fake_source", identifier: "b", position: 1)

        delete "/admin/dashboard/reports/mount.json",
               params: {
                 source: "fake_source",
                 identifier: "a",
               }

        expect(response.status).to eq(204)
        expect(AdminDashboardReport.pluck(:identifier)).to eq(["b"])
      end

      # parity: dashboard.api.succeeds-report-not-mounted
      it "succeeds when the report is not mounted" do
        delete "/admin/dashboard/reports/mount.json",
               params: {
                 source: "fake_source",
                 identifier: "missing",
               }

        expect(response.status).to eq(204)
      end
    end
  end

  describe "#toggle_feature" do
    before do
      mock_upcoming_change_metadata(
        enable_form_templates: {
          impact: "feature,all_members",
          status: :experimental,
        },
      )
    end

    # parity: dashboard.whats-new.toggle
    it "lets an admin turn an upcoming change on from What's new" do
      sign_in(admin)
      SiteSetting.enable_form_templates = false

      post "/admin/toggle-feature.json",
           params: {
             setting_name: "enable_form_templates",
             enabled: true,
           }

      expect(response.status).to eq(200)
      expect(SiteSetting.enable_form_templates).to eq(true)
    end

    # parity: dashboard.whats-new.toggle.unknown
    it "returns 403 for a setting that is not an upcoming change" do
      sign_in(admin)

      post "/admin/toggle-feature.json", params: { setting_name: "title", enabled: true }

      expect(response.status).to eq(403)
    end

    # parity: dashboard.whats-new.toggle.access
    it "returns 403 for a moderator and 404 for a user" do
      sign_in(moderator)
      post "/admin/toggle-feature.json",
           params: {
             setting_name: "enable_form_templates",
             enabled: true,
           }
      expect(response.status).to eq(403)

      sign_in(user)
      post "/admin/toggle-feature.json",
           params: {
             setting_name: "enable_form_templates",
             enabled: true,
           }
      expect(response.status).to eq(404)
    end
  end
end
