# frozen_string_literal: true

describe "Standalone scripts" do
  fab!(:topic)
  fab!(:post) { Fabricate(:post, topic:) }

  it "serves the health check without loading Ember", browser_features: :navigation_status do
    visit "/srv/status"

    expect(page.status_code).to eq(200)
    expect(page).to have_text("ok", exact: true)
    expect(page).to have_no_css("discourse-assets", visible: :all)
  end

  describe "browser-detect.js / browser-update.js" do
    it "does not flag a supported browser as unsupported" do
      visit("/")

      expect(page).to have_css("#main-outlet")
      expect(page).to have_css(
        "script[data-discourse-entrypoint='js/browser-detect']",
        visible: :all,
      )
      expect(page).to have_css("script[src*='browser-update']", visible: :all)

      expect(page.evaluate_script("!!window.unsupportedBrowser")).to eq(false)
      expect(page).to have_no_css(".buorg")
      expect(page).to have_no_css("body.crawler")
    end
  end

  describe "onpopstate-handler.js" do
    it "registers a popstate handler on the 404 page" do
      visit("/this-route-definitely-does-not-exist")

      expect(page).to have_css(
        "script[data-discourse-entrypoint='js/onpopstate-handler']",
        visible: :all,
      )
      expect(page.evaluate_script("typeof window.onpopstate")).to eq("function")
    end
  end

  context "with Google analytics scripts", browser_features: :network_interception do
    before do
      page.driver.with_browser_page do |browser_page|
        browser_page.route(
          /googletagmanager\.com|google-analytics\.com/,
          ->(route, _request) { route.fulfill(status: 204, body: "") },
        )
      end
    end

    describe "google-tag-manager.js" do
      before { SiteSetting.gtm_container_id = "GTM-ABCDEF" }

      it "initializes the dataLayer when a container id is configured" do
        visit("/")

        expect(page.evaluate_script("Array.isArray(window.dataLayer)")).to eq(true)
        expect(
          page.evaluate_script("window.dataLayer.some((entry) => entry && entry['gtm.start'])"),
        ).to eq(true)
      end
    end

    describe "google-universal-analytics-v3.js" do
      before do
        Rails.env.stubs(:production?).returns(true)
        SiteSetting.ga_version = "v3_analytics"
        SiteSetting.ga_universal_tracking_code = "UA-123456-1"
      end

      it "defines the ga function" do
        visit("/")

        expect(page.evaluate_script("typeof window.ga")).to eq("function")
      end
    end

    describe "google-universal-analytics-v4.js" do
      before do
        Rails.env.stubs(:production?).returns(true)
        SiteSetting.ga_version = "v4_gtag"
        SiteSetting.ga_universal_tracking_code = "G-ABCDEF"
      end

      it "defines the gtag function" do
        visit("/")

        expect(page.evaluate_script("typeof window.gtag")).to eq("function")
      end
    end
  end

  describe "print-page.js" do
    it "triggers the browser print dialog on the topic print page",
       browser_features: :document_preload do
      page.driver.with_browser_page do |browser_page|
        browser_page.add_init_script(
          script: "window.print = () => { window.__printCalled = true; };",
        )
      end

      visit("/t/#{topic.slug}/#{topic.id}/print")

      try_until_success { expect(page.evaluate_script("!!window.__printCalled")).to eq(true) }
    end
  end

  describe "pageview.js", browser_features: :request_events do
    it "sends a beacon pageview tracking request on a non-ember page" do
      pageview_requests = []
      page.driver.with_browser_page do |browser_page|
        browser_page.on(
          "request",
          ->(request) { pageview_requests << request.url if request.url.end_with?("/srv/pv") },
        )
      end

      visit("/safe-mode")

      try_until_success { expect(pageview_requests).not_to be_empty }
    end

    it "does not send tracking requests when request tracking is disabled in development" do
      original_track_requests = ENV.delete("TRACK_REQUESTS")
      Rails.env.stubs(:development?).returns(true)
      tracking_requests = []
      page.driver.with_browser_page do |browser_page|
        browser_page.on(
          "request",
          lambda { |request| tracking_requests << request.url if request.url.end_with?("/srv/pv") },
        )
      end

      visit("/safe-mode")

      expect(page).to have_css("script[data-discourse-entrypoint='js/pageview']", visible: :all)
      expect(tracking_requests).to eq([])
    ensure
      ENV["TRACK_REQUESTS"] = original_track_requests if original_track_requests
    end
  end

  describe "publish.js" do
    fab!(:published_page) { Fabricate(:published_page, topic:, public: true) }

    before { SiteSetting.enable_page_publishing = true }

    it "renders a published page without script errors",
       browser_features: :document_start_diagnostics do
      page_errors = []
      page.driver.with_browser_page do |browser_page|
        browser_page.on("pageerror", ->(error) { page_errors << error.message })
      end

      visit("/pub/#{published_page.slug}")

      expect(page).to have_css(".published-page-content-body")
      expect(page).to have_css("script[data-discourse-entrypoint='js/publish']", visible: :all)
      expect(page_errors).to eq([])
    end
  end

  describe "embed-application.js" do
    before { SiteSetting.embed_any_origin = true }

    it "posts a resize message to the parent frame", browser_features: :document_preload do
      page.driver.with_browser_page do |browser_page|
        browser_page.add_init_script(
          script:
            "window.addEventListener('message', (event) => { window.__embedMessage = event.data; });",
        )
      end

      visit("/embed/comments?topic_id=#{topic.id}")

      expect(page).to have_css(
        "script[data-discourse-entrypoint='js/embed-application']",
        visible: :all,
      )
      try_until_success do
        expect(page.evaluate_script("window.__embedMessage?.type")).to eq("discourse-resize")
      end
    end
  end
end
