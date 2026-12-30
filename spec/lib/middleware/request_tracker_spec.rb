# frozen_string_literal: true

RSpec.describe Middleware::RequestTracker do
  def env(opts = {})
    path = opts.delete(:path) || "/path?bla=1"
    create_request_env(path: path).merge(
      "HTTP_HOST" => "http://test.com",
      "HTTP_USER_AGENT" =>
        "Mozilla/5.0 (Windows NT 6.1) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/41.0.2228.0 Safari/537.36",
      "REQUEST_METHOD" => "GET",
      "HTTP_ACCEPT" =>
        "text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,image/apng,*/*;q=0.8",
      "rack.input" => StringIO.new,
    ).merge(opts)
  end

  before do
    ApplicationRequest.delete_all
    ApplicationRequest.enable
    CachedCounting.reset
    CachedCounting.enable
  end

  after do
    CachedCounting.reset
    ApplicationRequest.disable
    CachedCounting.disable
  end

  describe "full request" do
    it "can handle rogue user agents" do
      agent = (+"Evil Googlebot String \xc3\x28").force_encoding("Windows-1252")

      middleware =
        Middleware::RequestTracker.new(->(env) { ["200", { "Content-Type" => "text/html" }, [""]] })
      middleware.call(env("HTTP_USER_AGENT" => agent))

      CachedCounting.flush

      expect(WebCrawlerRequest.where(user_agent: agent.encode("utf-8")).count).to eq(1)
    end

    it "can handle rogue user agents with invalid bytes sequences" do
      agent = (+"Evil Googlebot String \xc3\x28").force_encoding("ASCII") # encode("utf-8") -> InvalidByteSequenceError

      expect {
        middleware =
          Middleware::RequestTracker.new(
            ->(env) { ["200", { "Content-Type" => "text/html" }, [""]] },
          )
        middleware.call(env("HTTP_USER_AGENT" => agent))

        CachedCounting.flush

        expect(
          WebCrawlerRequest.where(
            user_agent: agent.encode("utf-8", invalid: :replace, undef: :replace),
          ).count,
        ).to eq(1)
      }.not_to raise_error
    end

    it "can handle rogue user agents with undefined characters in the destination encoding" do
      agent = (+"Evil Googlebot String \xc3\x28").force_encoding("ASCII-8BIT") # encode("utf-8") -> UndefinedConversionError

      expect {
        middleware =
          Middleware::RequestTracker.new(
            ->(env) { ["200", { "Content-Type" => "text/html" }, [""]] },
          )
        middleware.call(env("HTTP_USER_AGENT" => agent))

        CachedCounting.flush

        expect(
          WebCrawlerRequest.where(
            user_agent: agent.encode("utf-8", invalid: :replace, undef: :replace),
          ).count,
        ).to eq(1)
      }.not_to raise_error
    end

    it "truncates oversized crawler user agents so they fit in the database index" do
      rng = Random.new(123)
      alphabet = [*"a".."z", *"A".."Z", *"0".."9"]
      agent = "BadBot/" + Array.new(3000) { alphabet[rng.rand(alphabet.length)] }.join

      middleware =
        Middleware::RequestTracker.new(->(env) { ["200", { "Content-Type" => "text/html" }, [""]] })
      middleware.call(env("HTTP_USER_AGENT" => agent))

      CachedCounting.flush

      expected = agent.byteslice(0, WebCrawlerRequest::MAX_USER_AGENT_BYTES)
      expect(WebCrawlerRequest.where(user_agent: expected).count).to eq(1)
    end

    it "truncates multi-byte crawler user agents by byte size" do
      agent = "Bot/" + (0x1F300..0x1F6FF).map { |cp| cp.chr(Encoding::UTF_8) }.join

      middleware =
        Middleware::RequestTracker.new(->(env) { ["200", { "Content-Type" => "text/html" }, [""]] })
      middleware.call(env("HTTP_USER_AGENT" => agent))

      CachedCounting.flush

      record = WebCrawlerRequest.last
      expect(record).to be_present
      expect(record.user_agent).to be_valid_encoding
      expect(record.user_agent.bytesize).to be <= WebCrawlerRequest::MAX_USER_AGENT_BYTES
    end
  end

  describe "log_request" do
    before do
      freeze_time
      ApplicationRequest.clear_cache!
    end

    it "adds the appropriate response header based on implicit tracking (HTML requests)" do
      middleware =
        Middleware::RequestTracker.new(
          lambda { |env| [200, { "Content-Type" => "text/html" }, ["OK"]] },
        )
      status, headers = middleware.call(env)

      expect(status).to eq(200)
      expect(headers["X-Discourse-TrackView"]).to eq("1")
    end

    it "counts navigations flagged by tabs from the previous release as legacy page views" do
      data =
        Middleware::RequestTracker.get_data(
          env("HTTP_DISCOURSE_TRACK_VIEW" => "1", "HTTP_X_REQUESTED_WITH" => "XMLHttpRequest"),
          ["200", { "Content-Type" => "application/json" }],
          0.1,
        )
      Middleware::RequestTracker.log_request(data)
      CachedCounting.flush

      expect(ApplicationRequest.page_view_anon.first.count).to eq(1)
      expect(ApplicationRequest.page_view_anon_browser_beacon.first).to be_nil
    end

    it "can log requests correctly" do
      data =
        Middleware::RequestTracker.get_data(
          env("HTTP_USER_AGENT" => "AdsBot-Google (+http://www.google.com/adsbot.html)"),
          ["200", { "Content-Type" => "text/html" }],
          0.1,
        )

      Middleware::RequestTracker.log_request(data)

      data =
        Middleware::RequestTracker.get_data(
          env(
            "HTTP_USER_AGENT" =>
              "Mozilla/5.0 (iPhone; CPU iPhone OS 8_1 like Mac OS X) AppleWebKit/600.1.4 (KHTML, like Gecko) Version/8.0 Mobile/12B410 Safari/600.1.4",
          ),
          ["200", { "Content-Type" => "text/html" }],
          0.1,
        )

      Middleware::RequestTracker.log_request(data)

      # /srv/status is never a tracked view because content-type is text/plain
      data =
        Middleware::RequestTracker.get_data(
          env("HTTP_USER_AGENT" => "kube-probe/1.18", "REQUEST_URI" => "/srv/status"),
          ["200", { "Content-Type" => "text/plain" }],
          0.1,
        )

      Middleware::RequestTracker.log_request(data)

      CachedCounting.flush

      expect(ApplicationRequest.http_total.first.count).to eq(3)
      expect(ApplicationRequest.http_2xx.first.count).to eq(3)

      expect(ApplicationRequest.page_view_anon.first.count).to eq(1)
      expect(ApplicationRequest.page_view_crawler.first.count).to eq(1)
      expect(ApplicationRequest.page_view_anon_mobile.first.count).to eq(1)
      expect(ApplicationRequest.page_view_anon_browser_beacon.first).to be_nil
    end

    describe "embed mode pageviews" do
      it "does not leak the initial embed HTML load into the legacy page_view_anon counter" do
        data =
          Middleware::RequestTracker.get_data(
            env(path: "/t/topic-slug/1?embed_mode=true"),
            ["200", { "Content-Type" => "text/html" }],
            0.1,
          )
        Middleware::RequestTracker.log_request(data)
        CachedCounting.flush

        expect(ApplicationRequest.page_view_anon.sum(:count)).to eq(0)
        expect(ApplicationRequest.page_view_embed.sum(:count)).to eq(0)
      end

      it "counts embed beacons only as embed page views" do
        body = {
          session_id: "abc",
          url: "https://example.com/t/slug/1",
          referrer: "https://host.example/page",
          embed: true,
          navigation: true,
        }.to_json

        data =
          Middleware::RequestTracker.get_data(
            env(
              "REQUEST_METHOD" => "POST",
              :path => Discourse.beacon_pv_tracking_path,
              "rack.input" => StringIO.new(body),
            ),
            ["204", {}],
            0.1,
          )
        Middleware::RequestTracker.log_request(data)
        CachedCounting.flush

        expect(data[:is_embed]).to eq(true)
        expect(ApplicationRequest.page_view_embed.sum(:count)).to eq(1)
        expect(ApplicationRequest.page_view_anon_browser_beacon.sum(:count)).to eq(0)
        expect(ApplicationRequest.page_view_anon.sum(:count)).to eq(0)
      end

      it "survives requests with a missing or unreadable body" do
        # POST without a rack.input must not raise while detecting `is_embed` —
        # we only care about the query string, not the body.
        expect {
          Middleware::RequestTracker.get_data(
            env(
              "REQUEST_METHOD" => "POST",
              :path => "/srv/something?embed_mode=true",
              "rack.input" => nil,
            ),
            ["200", {}],
            0.1,
          )
        }.not_to raise_error
      end

      it "survives malformed query strings while detecting embed mode" do
        data = nil
        expect {
          data =
            Middleware::RequestTracker.get_data(
              env(path: "/?foo=1&foo%5B1%5D=2"),
              ["200", { "Content-Type" => "text/html" }],
              0.1,
            )
        }.not_to raise_error
        expect(data[:is_embed]).to eq(false)
      end

      it "still counts crawlers as page_view_crawler even on embed URLs" do
        data =
          Middleware::RequestTracker.get_data(
            env(
              :path => "/t/topic-slug/1?embed_mode=true",
              "HTTP_USER_AGENT" => "AdsBot-Google (+http://www.google.com/adsbot.html)",
            ),
            ["200", { "Content-Type" => "text/html" }],
            0.1,
          )
        Middleware::RequestTracker.log_request(data)
        CachedCounting.flush

        expect(ApplicationRequest.page_view_crawler.first.count).to eq(1)
        expect(ApplicationRequest.page_view_embed.sum(:count)).to eq(0)
      end
    end

    it "logs API requests correctly" do
      data =
        Middleware::RequestTracker.get_data(
          env("_DISCOURSE_API" => "1"),
          ["200", { "Content-Type" => "text/json" }],
          0.1,
        )

      Middleware::RequestTracker.log_request(data)

      data =
        Middleware::RequestTracker.get_data(
          env("_DISCOURSE_API" => "1"),
          ["404", { "Content-Type" => "text/json" }],
          0.1,
        )

      Middleware::RequestTracker.log_request(data)

      data =
        Middleware::RequestTracker.get_data(env("_DISCOURSE_USER_API" => "1"), ["200", {}], 0.1)

      Middleware::RequestTracker.log_request(data)
      CachedCounting.flush

      expect(ApplicationRequest.http_total.first.count).to eq(3)
      expect(ApplicationRequest.http_2xx.first.count).to eq(2)

      expect(ApplicationRequest.api.first.count).to eq(2)
      expect(ApplicationRequest.user_api.first.count).to eq(1)
    end

    it "can log Discourse user agent requests correctly" do
      # log discourse api agents as crawlers for page view stats...
      data =
        Middleware::RequestTracker.get_data(
          env("HTTP_USER_AGENT" => "DiscourseAPI Ruby Gem 0.19.0"),
          ["200", { "Content-Type" => "text/html" }],
          0.1,
        )

      Middleware::RequestTracker.log_request(data)

      CachedCounting.flush
      CachedCounting.reset

      expect(ApplicationRequest.page_view_crawler.first.count).to eq(1)

      # ...but count our mobile app user agents as regular visits
      data =
        Middleware::RequestTracker.get_data(
          env("HTTP_USER_AGENT" => "Mozilla/5.0 AppleWebKit/605.1.15 Mobile/15E148 DiscourseHub)"),
          ["200", { "Content-Type" => "text/html" }],
          0.1,
        )

      Middleware::RequestTracker.log_request(data)

      CachedCounting.flush

      expect(ApplicationRequest.page_view_crawler.first.count).to eq(1)
      expect(ApplicationRequest.page_view_anon.first.count).to eq(1)
    end

    describe "topic views" do
      fab!(:topic)
      fab!(:post) { Fabricate(:post, topic: topic) }
      fab!(:user) { Fabricate(:user, active: true) }

      let!(:auth_cookie) do
        token = UserAuthToken.generate!(user_id: user.id)
        create_auth_cookie(
          token: token.unhashed_auth_token,
          user_id: user.id,
          trust_level: user.trust_level,
          issued_at: 5.minutes.ago,
        )
      end

      def log_topic_view(authenticated: false)
        body = { session_id: "abc", url: topic.url, topic_id: topic.id }.to_json
        headers = {
          :path => Discourse.beacon_pv_tracking_path,
          "REQUEST_METHOD" => "POST",
          "action_dispatch.remote_ip" => "127.0.0.1",
          "rack.input" => StringIO.new(body),
        }
        headers["HTTP_COOKIE"] = "_t=#{auth_cookie};" if authenticated

        data = Middleware::RequestTracker.get_data(env(headers), ["204", {}], 0.1)
        Middleware::RequestTracker.log_request(data)
        data
      end

      it "logs topic views correctly for logged in users" do
        data = log_topic_view(authenticated: true)

        expect(data[:topic_id]).to eq(topic.id)
        expect(data[:request_remote_ip]).to eq("127.0.0.1")
        expect(data[:current_user_id]).to eq(user.id)
        CachedCounting.flush

        expect(TopicViewItem.exists?(topic_id: topic.id, user_id: user.id, ip_address: nil)).to eq(
          true,
        )
        expect(
          TopicViewStat.exists?(
            topic_id: topic.id,
            anonymous_views: 0,
            logged_in_views: 1,
            viewed_at: Time.zone.now.to_date,
          ),
        ).to eq(true)
      end

      it "does not log topic views for topics the user cannot access" do
        topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))
        log_topic_view(authenticated: true)
        CachedCounting.flush

        expect(TopicViewItem.exists?(topic_id: topic.id, user_id: user.id, ip_address: nil)).to eq(
          false,
        )
        expect(
          TopicViewStat.exists?(
            topic_id: topic.id,
            anonymous_views: 0,
            logged_in_views: 1,
            viewed_at: Time.zone.now.to_date,
          ),
        ).to eq(false)
      end

      it "logs topic views correctly for anonymous" do
        data = log_topic_view

        expect(data[:topic_id]).to eq(topic.id)
        expect(data[:request_remote_ip]).to eq("127.0.0.1")
        expect(data[:current_user_id]).to eq(nil)
        CachedCounting.flush

        expect(
          TopicViewItem.exists?(topic_id: topic.id, user_id: nil, ip_address: "127.0.0.1"),
        ).to eq(true)
        expect(
          TopicViewStat.exists?(
            topic_id: topic.id,
            anonymous_views: 1,
            logged_in_views: 0,
            viewed_at: Time.zone.now.to_date,
          ),
        ).to eq(true)
      end

      it "does not log topic views for topics the anonymous user cannot access" do
        topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))
        log_topic_view
        CachedCounting.flush

        expect(
          TopicViewItem.exists?(topic_id: topic.id, user_id: nil, ip_address: "127.0.0.1"),
        ).to eq(false)
        expect(
          TopicViewStat.exists?(
            topic_id: topic.id,
            anonymous_views: 1,
            logged_in_views: 0,
            viewed_at: Time.zone.now.to_date,
          ),
        ).to eq(false)
      end
    end

    context "when ignoring anonymous page views" do
      let(:anon_data) do
        Middleware::RequestTracker.get_data(
          env(
            "HTTP_USER_AGENT" =>
              "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/90.0.4430.72 Safari/537.36",
          ),
          ["200", { "Content-Type" => "text/html" }],
          0.1,
        )
      end

      let(:logged_in_data) do
        user = Fabricate(:user, active: true)
        token = UserAuthToken.generate!(user_id: user.id)
        cookie =
          create_auth_cookie(
            token: token.unhashed_auth_token,
            user_id: user.id,
            trust_level: user.trust_level,
            issued_at: 5.minutes.ago,
          )
        Middleware::RequestTracker.get_data(
          env(
            "HTTP_USER_AGENT" =>
              "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/90.0.4430.72 Safari/537.36",
            "HTTP_COOKIE" => "_t=#{cookie};",
          ),
          ["200", { "Content-Type" => "text/html" }],
          0.1,
        )
      end

      it "does not ignore anonymous requests for public sites" do
        SiteSetting.login_required = false

        Middleware::RequestTracker.log_request(anon_data)
        Middleware::RequestTracker.log_request(logged_in_data)

        CachedCounting.flush

        expect(ApplicationRequest.http_total.first.count).to eq(2)
        expect(ApplicationRequest.http_2xx.first.count).to eq(2)

        expect(ApplicationRequest.page_view_logged_in.first.count).to eq(1)
        expect(ApplicationRequest.page_view_anon.first.count).to eq(1)
      end

      it "ignores anonymous requests for private sites" do
        SiteSetting.login_required = true

        Middleware::RequestTracker.log_request(anon_data)
        Middleware::RequestTracker.log_request(logged_in_data)

        CachedCounting.flush

        expect(ApplicationRequest.http_total.first.count).to eq(2)
        expect(ApplicationRequest.http_2xx.first.count).to eq(2)

        expect(ApplicationRequest.page_view_logged_in.first.count).to eq(1)
        expect(ApplicationRequest.page_view_anon.first).to eq(nil)
      end
    end
  end

  describe "beacon pageview tracking via /srv/pv" do
    before do
      freeze_time
      ApplicationRequest.clear_cache!
    end

    def beacon_env(body_hash, extra = {})
      json_body = JSON.generate(body_hash)
      env(
        {
          :path => "/srv/pv",
          "HTTP_HOST" => "test.localhost",
          "REQUEST_METHOD" => "POST",
          "CONTENT_TYPE" => "application/json",
          "rack.input" => StringIO.new(json_body),
        }.merge(extra),
      )
    end

    let(:same_origin) { { "HTTP_ORIGIN" => "http://test.localhost" } }

    context "with an admin page" do
      fab!(:moderator)
      let(:middleware) { described_class.new(->(_env) { [200, {}, ["OK"]] }) }
      let(:key) { "admin.new_navigation.registry.tabs.logs_and_screening.staff_actions.name" }
      let(:path) { "/admin/features/logs-and-screening/staff-actions?filters=x" }

      def track_page(user, url: "#{Discourse.base_url}#{path}", admin_page: key, **extra)
        token = UserAuthToken.generate!(user_id: user.id)
        cookie =
          create_auth_cookie(
            token: token.unhashed_auth_token,
            user_id: user.id,
            trust_level: user.trust_level,
            issued_at: 5.minutes.ago,
          )
        middleware.call(
          beacon_env(
            { url:, session_id: "abc", admin_page:, **extra },
            same_origin.merge(
              :path => Discourse.beacon_pv_tracking_path,
              "HTTP_COOKIE" => "_t=#{cookie};",
              "action_dispatch.remote_ip" => "1.2.3.4",
            ),
          ),
        )
      end

      it "records a staff visit and a regular pageview from one beacon on a subfolder site" do
        set_subfolder "/forum"
        Scheduler::Defer.capture_later do
          expect(track_page(moderator).first).to eq(204)
          expect(AdminPageVisit.count).to eq(0)
        end

        expect(AdminPageVisit.sole).to have_attributes(
          user_id: moderator.id,
          url: path,
          i18n_key: key,
          icon: "user-shield",
        )
        expect(BrowserPageviewEvent.sole.url).to eq("#{Discourse.base_url}#{path}")
      end

      it "ignores a signed cookie for a revoked session" do
        token = UserAuthToken.generate!(user_id: moderator.id)
        cookie = create_auth_cookie(token: token.unhashed_auth_token, user_id: moderator.id)
        token.destroy!

        middleware.call(
          beacon_env(
            { url: "#{Discourse.base_url}#{path}", session_id: "abc", admin_page: key },
            same_origin.merge(
              "HTTP_COOKIE" => "_t=#{cookie};",
              "action_dispatch.remote_ip" => "1.2.3.4",
            ),
          ),
        )

        expect(AdminPageVisit.count).to eq(0)
      end

      it "stores only the detail name alongside the tab key and refreshes it on a repeat visit" do
        url = "#{Discourse.base_url}/admin/features/badges/badges/1"
        admin_page = "admin.new_navigation.registry.tabs.badges.badges.name"
        track_page(moderator, url:, admin_page:, admin_page_dynamic_title: "Welcome")
        expect(AdminPageVisit.sole).to have_attributes(
          i18n_key: admin_page,
          dynamic_title: "Welcome",
        )

        track_page(moderator, url:, admin_page:, admin_page_dynamic_title: "Welcome back")
        expect(AdminPageVisit.sole.dynamic_title).to eq("Welcome back")
      end

      it "keeps the visit without an invalid detail name" do
        [["bad"], "x" * 101, "a\0b"].each_with_index do |title, index|
          track_page(
            moderator,
            url: "#{Discourse.base_url}#{path}#{index}",
            admin_page_dynamic_title: title,
          )
        end
        expect(AdminPageVisit.pluck(:dynamic_title)).to eq([nil, nil, nil])
      end

      it "does not restore visits after the user clears history" do
        Scheduler::Defer.capture_later do
          track_page(moderator)
          AdminPageVisit.clear!(moderator)
        end
        expect(AdminPageVisit.count).to eq(0)
      end

      it "ignores non-staff, embeds, unrelated URLs and unknown keys" do
        track_page(Fabricate(:user))
        track_page(moderator, embed: true)
        track_page(moderator, url: "https://other.example/admin")
        track_page(moderator, url: "#{Discourse.base_url}/latest")
        track_page(moderator, url: "#{Discourse.base_url}/admin/history")
        track_page(moderator, admin_page: "admin.new_navigation.registry.items.missing.name")
        track_page(moderator, admin_page: [key])

        expect(AdminPageVisit.count).to eq(0)
      end
    end

    it "returns 204 and does not call the app" do
      app_called = false
      middleware =
        Middleware::RequestTracker.new(
          lambda do |env|
            app_called = true
            [200, {}, ["OK"]]
          end,
        )
      status, = middleware.call(beacon_env({}, same_origin))

      expect(status).to eq(204)
      expect(app_called).to eq(false)
    end

    it "returns 204 for beacon requests in a subfolder setup" do
      set_subfolder "/forum"
      middleware = Middleware::RequestTracker.new(lambda { |env| [200, {}, ["OK"]] })
      status, = middleware.call(beacon_env({}, same_origin.merge(path: "/forum/srv/pv")))

      expect(status).to eq(204)
    end

    it "handles malformed JSON body gracefully" do
      middleware = Middleware::RequestTracker.new(lambda { |env| [200, {}, ["OK"]] })
      status, =
        middleware.call(
          env(
            :path => "/srv/pv",
            "HTTP_HOST" => "test.localhost",
            "HTTP_ORIGIN" => "http://test.localhost",
            "REQUEST_METHOD" => "POST",
            "CONTENT_TYPE" => "application/json",
            "rack.input" => StringIO.new("not json"),
          ),
        )

      expect(status).to eq(204)
    end

    it "increments browser counters without emitting beacon events" do
      DiscourseIpInfo.stubs(:get).returns(country_code: "US")
      middleware = Middleware::RequestTracker.new(lambda { |env| [200, {}, ["OK"]] })

      events =
        DiscourseEvent.track_events(:beacon_browser_pageview) do
          middleware.call(
            beacon_env(
              {
                url: "https://test.com/t/topic/123",
                referrer: "https://test.com/",
                session_id: "abc123",
                topic_id: 123,
              },
              same_origin,
            ),
          )
        end

      CachedCounting.flush

      expect(ApplicationRequest.page_view_anon_browser_beacon.first.count).to eq(1)
      expect(ApplicationRequest.page_view_anon.first).to be_nil
      expect(events).to be_empty
    end

    it "counts in-app navigation beacons as legacy page views" do
      middleware = Middleware::RequestTracker.new(lambda { |env| [200, {}, ["OK"]] })

      _, headers =
        middleware.call(
          beacon_env(
            { url: "https://test.com/t/topic/123", session_id: "abc123", navigation: true },
            same_origin,
          ),
        )

      CachedCounting.flush

      expect(headers["X-Discourse-TrackView"]).to eq("1")
      expect(ApplicationRequest.page_view_anon.first.count).to eq(1)
      expect(ApplicationRequest.page_view_anon_browser_beacon.first.count).to eq(1)
    end

    it "does not count rate limited beacons" do
      data =
        Middleware::RequestTracker.get_data(
          beacon_env({ url: "https://test.com/latest", session_id: "abc123", navigation: true }),
          ["429", {}],
          0.1,
        )
      Middleware::RequestTracker.log_request(data)
      CachedCounting.flush

      expect(ApplicationRequest.page_view_anon.first).to be_nil
      expect(ApplicationRequest.page_view_anon_browser_beacon.first).to be_nil
    end

    it "persists beacon pageviews to browser_pageview_events" do
      DiscourseIpInfo.stubs(:get).returns(country_code: "US")
      middleware = Middleware::RequestTracker.new(lambda { |env| [200, {}, ["OK"]] })

      expect {
        middleware.call(
          beacon_env(
            {
              url: "https://test.com/t/topic/123",
              referrer: "https://test.com/",
              language: "en-US",
              session_id: "abc123",
              topic_id: 123,
            },
            same_origin.merge("action_dispatch.remote_ip" => "1.2.3.4"),
          ),
        )
      }.to change { BrowserPageviewEvent.count }.by(1)

      event = BrowserPageviewEvent.last
      expect(event.url).to eq("https://test.com/t/topic/123")
      expect(event.referrer).to eq("https://test.com/")
      expect(event.language).to eq("en-US")
      expect(event.session_id).to eq("abc123")
      expect(event.topic_id).to eq(123)
      expect(event.country_code).to eq("US")
      expect(event.ip_address.to_s).to eq("1.2.3.4")
    end

    it "persists beacon pageviews containing invalid UTF-8" do
      middleware = Middleware::RequestTracker.new(lambda { |env| [200, {}, ["OK"]] })
      body =
        %({"url":"https://test.com/","referrer":"https://test.com/\xC0\xA7","session_id":"abc123"})

      expect {
        middleware.call(
          beacon_env(
            {},
            same_origin.merge(
              "rack.input" => StringIO.new(body.b),
              "action_dispatch.remote_ip" => "1.2.3.4",
            ),
          ),
        )
      }.to change { BrowserPageviewEvent.count }.by(1)

      expect(BrowserPageviewEvent.last.referrer).to eq("https://test.com/\uFFFD\uFFFD")
    end

    it "skips beacon page view when the remote IP resolves to a crawler ASN" do
      DiscourseIpInfo.stubs(:get).returns({ asn: SiteSetting.crawler_asns_map.first.to_i })
      middleware = Middleware::RequestTracker.new(lambda { |env| [200, {}, ["OK"]] })
      middleware.call(beacon_env({}, same_origin.merge("action_dispatch.remote_ip" => "1.2.3.4")))
      CachedCounting.flush

      expect(ApplicationRequest.page_view_anon_browser_beacon.first).to be_nil
    end

    it "counts beacon page view when the remote IP is not a crawler ASN" do
      DiscourseIpInfo.stubs(:get).returns({ asn: 1 })
      middleware = Middleware::RequestTracker.new(lambda { |env| [200, {}, ["OK"]] })
      middleware.call(beacon_env({}, same_origin.merge("action_dispatch.remote_ip" => "1.2.3.4")))
      CachedCounting.flush

      expect(ApplicationRequest.page_view_anon_browser_beacon.first.count).to eq(1)
    end

    it "returns 403 for cross-origin beacon requests" do
      middleware = Middleware::RequestTracker.new(lambda { |env| [200, {}, ["OK"]] })
      status, = middleware.call(beacon_env({}, { "HTTP_ORIGIN" => "https://evil.example" }))
      CachedCounting.flush

      expect(status).to eq(403)
      expect(ApplicationRequest.page_view_anon_browser_beacon.first).to be_nil
    end

    it "returns 403 when Origin and Referer are both absent" do
      middleware = Middleware::RequestTracker.new(lambda { |env| [200, {}, ["OK"]] })
      status, = middleware.call(beacon_env({}))
      CachedCounting.flush

      expect(status).to eq(403)
      expect(ApplicationRequest.page_view_anon_browser_beacon.first).to be_nil
    end

    it "returns 403 when Origin matches the request Host but differs from the canonical hostname" do
      SiteSetting.force_hostname = "canonical.example"
      middleware = Middleware::RequestTracker.new(lambda { |env| [200, {}, ["OK"]] })
      status, =
        middleware.call(
          beacon_env({}, { "HTTP_HOST" => "evil.example", "HTTP_ORIGIN" => "http://evil.example" }),
        )
      CachedCounting.flush

      expect(status).to eq(403)
      expect(ApplicationRequest.page_view_anon_browser_beacon.first).to be_nil
    end

    it "accepts beacon when Origin is absent but Referer is same-origin" do
      middleware = Middleware::RequestTracker.new(lambda { |env| [200, {}, ["OK"]] })
      status, =
        middleware.call(beacon_env({}, { "HTTP_REFERER" => "http://test.localhost/some/page" }))

      expect(status).to eq(204)
    end

    it "accepts beacon when Origin uses a different scheme than the site's base URL" do
      middleware = Middleware::RequestTracker.new(lambda { |env| [200, {}, ["OK"]] })
      status, = middleware.call(beacon_env({}, { "HTTP_ORIGIN" => "https://test.localhost" }))
      CachedCounting.flush

      expect(status).to eq(204)
      expect(ApplicationRequest.page_view_anon_browser_beacon.first.count).to eq(1)
    end

    it "handles beacon requests without passing them to the app" do
      app_called = false
      middleware =
        Middleware::RequestTracker.new(
          lambda do |env|
            app_called = true
            [404, {}, ["unknown app path"]]
          end,
        )

      status, = middleware.call(beacon_env({}, same_origin))

      expect(status).to eq(204)
      expect(app_called).to eq(false)
    end
  end

  describe "rate limiting" do
    let(:fake_logger) { FakeLogger.new }

    before do
      RateLimiter.enable
      RateLimiter.clear_all_global!

      Rails.logger.broadcast_to(fake_logger)
      # rate limiter tests depend on checks for retry-after
      # they can be sensitive to clock skew during test runs
      freeze_time_safe
    end

    after { Rails.logger.stop_broadcasting_to(fake_logger) }

    let(:middleware) do
      app = lambda { |env| [200, {}, ["OK"]] }

      Middleware::RequestTracker.new(app)
    end

    it "does nothing if configured to do nothing" do
      global_setting :max_reqs_per_ip_mode, "none"
      global_setting :max_reqs_per_ip_per_10_seconds, 1

      status, _ = middleware.call(env)
      status, _ = middleware.call(env)

      expect(status).to eq(200)
    end

    it "blocks private IPs if not skipped" do
      global_setting :max_reqs_per_ip_per_10_seconds, 1
      global_setting :max_reqs_per_ip_mode, "warn+block"
      global_setting :max_reqs_rate_limit_on_private, true

      addresses = %w[
        127.1.2.3
        127.0.0.2
        192.168.1.2
        10.0.1.2
        172.16.9.8
        172.19.1.2
        172.20.9.8
        172.29.1.2
        172.30.9.8
        172.31.1.2
      ]
      warn_count = 1
      addresses.each do |addr|
        env1 = env("REMOTE_ADDR" => addr)

        status, _ = middleware.call(env1)
        status, _ = middleware.call(env1)

        expect(fake_logger.warnings.count { |w| w.include?("Global rate limit exceeded") }).to eq(
          warn_count,
        )
        expect(status).to eq(429)
        warn_count += 1
      end
    end

    it "blocks if the ip isn't static skipped" do
      global_setting :max_reqs_per_ip_per_10_seconds, 1
      global_setting :max_reqs_per_ip_mode, "block"

      env1 = env("REMOTE_ADDR" => "1.1.1.1")
      status, _ = middleware.call(env1)
      status, _ = middleware.call(env1)
      expect(status).to eq(429)
    end

    it "counts a blocked request as a 4xx" do
      global_setting :max_reqs_per_ip_per_10_seconds, 1
      global_setting :max_reqs_per_ip_mode, "block"

      env1 = env("REMOTE_ADDR" => "1.1.1.1")
      middleware.call(env1)

      CachedCounting.flush
      previous_4xx = ApplicationRequest.http_4xx.sum(:count)
      previous_total = ApplicationRequest.http_total.sum(:count)

      status, _ = middleware.call(env1)
      expect(status).to eq(429)

      CachedCounting.flush

      expect(ApplicationRequest.http_4xx.sum(:count) - previous_4xx).to eq(1)
      expect(ApplicationRequest.http_total.sum(:count) - previous_total).to eq(1)
    end

    it "counts a blocked crawler request as a 4xx" do
      SiteSetting.slow_down_crawler_user_agents = "badcrawler"

      middleware.call(env("HTTP_USER_AGENT" => "badcrawler"))

      CachedCounting.flush
      previous_4xx = ApplicationRequest.http_4xx.sum(:count)

      status, _ = middleware.call(env("HTTP_USER_AGENT" => "badcrawler"))
      expect(status).to eq(429)

      CachedCounting.flush

      expect(ApplicationRequest.http_4xx.sum(:count) - previous_4xx).to eq(1)
    end

    it "doesn't block if rate limiter is enabled but IP is on the static exception list" do
      stub_const(
        Middleware::RequestTracker,
        "STATIC_IP_SKIPPER",
        "177.33.14.73 191.209.88.192/30".split.map { |ip| IPAddr.new(ip) },
      ) do
        global_setting :max_reqs_per_ip_per_10_seconds, 1
        global_setting :max_reqs_per_ip_mode, "block"

        env1 = env("REMOTE_ADDR" => "177.33.14.73")
        env2 = env("REMOTE_ADDR" => "191.209.88.194")

        status, _ = middleware.call(env1)
        expect(status).to eq(200)

        status, _ = middleware.call(env1)
        expect(status).to eq(200)

        status, _ = middleware.call(env2)
        expect(status).to eq(200)

        status, _ = middleware.call(env2)
        expect(status).to eq(200)
      end
    end

    describe "health check rate limits" do
      def health_check_env(ip, subfolder: nil)
        request_env = env(:path => "#{subfolder}/srv/status", "REMOTE_ADDR" => ip)
        request_env.merge!("SCRIPT_NAME" => subfolder, "PATH_INFO" => "/srv/status") if subfolder
        request_env
      end

      before do
        global_setting :max_reqs_per_ip_per_10_seconds, 1
        global_setting :max_reqs_per_ip_mode, "block"
      end

      it "gives each backend its own budget in subfolder installs" do
        Discourse.stubs(:os_hostname).returns("backend-1")
        status, _ = middleware.call(health_check_env("1.2.3.4", subfolder: "/forum"))
        expect(status).to eq(200)

        Discourse.stubs(:os_hostname).returns("backend-2")
        status, _ = middleware.call(health_check_env("1.2.3.4", subfolder: "/forum"))
        expect(status).to eq(200)

        Discourse.stubs(:os_hostname).returns("backend-1")
        status, headers = middleware.call(health_check_env("1.2.3.4", subfolder: "/forum"))
        expect(status).to eq(429)
        expect(headers["Discourse-Rate-Limit-Error-Code"]).to eq("health_check_10_secs_limit")
      end

      it "keeps other paths on a separate rate limit budget" do
        status, _ = middleware.call(health_check_env("1.2.3.4"))
        expect(status).to eq(200)

        status, headers = middleware.call(health_check_env("1.2.3.4"))
        expect(status).to eq(429)
        expect(headers["Discourse-Rate-Limit-Error-Code"]).to eq("health_check_10_secs_limit")

        status, _ = middleware.call(env("REMOTE_ADDR" => "1.2.3.4"))
        expect(status).to eq(200)
      end
    end

    describe "crawler rate limits" do
      context "when there are multiple matching crawlers" do
        before { SiteSetting.slow_down_crawler_user_agents = "badcrawler2|badcrawler22" }

        it "only checks limits for the first match" do
          env = env("HTTP_USER_AGENT" => "badcrawler")

          status, _ = middleware.call(env)
          expect(status).to eq(200)
        end
      end

      it "compares user agents in a case-insensitive manner" do
        SiteSetting.slow_down_crawler_user_agents = "BaDCRawLer"
        env1 = env("HTTP_USER_AGENT" => "bADcrAWLer")
        env2 = env("HTTP_USER_AGENT" => "bADcrAWLer")

        status, _ = middleware.call(env1)
        expect(status).to eq(200)

        status, _ = middleware.call(env2)
        expect(status).to eq(429)
      end
    end

    describe "register_ip_skipper" do
      before do
        Middleware::RequestTracker.register_ip_skipper { |ip| ip == "1.1.1.2" }
        global_setting :max_reqs_per_ip_per_10_seconds, 1
        global_setting :max_reqs_per_ip_mode, "block"
      end

      after { Middleware::RequestTracker.unregister_ip_skipper }

      it "does not block skipped IP addresses" do
        env1 = env("REMOTE_ADDR" => "1.1.1.2")
        status, _ = middleware.call(env1)
        status, _ = middleware.call(env1)
        expect(status).to eq(200)
      end

      it "blocks if the ip isn't skipped" do
        env1 = env("REMOTE_ADDR" => "1.1.1.1")
        status, _ = middleware.call(env1)
        status, _ = middleware.call(env1)
        expect(status).to eq(429)
      end
    end

    it "does nothing for private IPs if skipped" do
      global_setting :max_reqs_per_ip_per_10_seconds, 1
      global_setting :max_reqs_per_ip_mode, "warn+block"
      global_setting :max_reqs_rate_limit_on_private, false

      addresses = %w[
        127.1.2.3
        127.0.3.1
        192.168.1.2
        10.0.1.2
        172.16.9.8
        172.19.1.2
        172.20.9.8
        172.29.1.2
        172.30.9.8
        172.31.1.2
      ]
      addresses.each do |addr|
        env1 = env("REMOTE_ADDR" => addr)

        status, _ = middleware.call(env1)
        status, _ = middleware.call(env1)

        expect(fake_logger.warnings.count { |w| w.include?("Global rate limit exceeded") }).to eq(0)
        expect(status).to eq(200)
      end
    end

    it "does warn if rate limiter is enabled via warn+block" do
      global_setting :max_reqs_per_ip_per_10_seconds, 1
      global_setting :max_reqs_per_ip_mode, "warn+block"

      env1 = env("REMOTE_ADDR" => "192.0.2.42")
      status, _ = middleware.call(env1)
      status, headers = middleware.call(env1)

      expect(fake_logger.warnings.count { |w| w.include?("Global rate limit exceeded") }).to eq(1)
      expect(status).to eq(429)
      expect(headers["Retry-After"]).to eq("10")
    end

    it "does warn if rate limiter is enabled" do
      global_setting :max_reqs_per_ip_per_10_seconds, 1
      global_setting :max_reqs_per_ip_mode, "warn"

      env1 = env("REMOTE_ADDR" => "192.0.2.42")
      status, _ = middleware.call(env1)
      status, _ = middleware.call(env1)

      expect(fake_logger.warnings.count { |w| w.include?("Global rate limit exceeded") }).to eq(1)
      expect(status).to eq(200)
    end

    it "allows assets for more requests" do
      global_setting :max_reqs_per_ip_per_10_seconds, 1
      global_setting :max_reqs_per_ip_mode, "block"
      global_setting :max_asset_reqs_per_ip_per_10_seconds, 3

      env1 = env("REMOTE_ADDR" => "1.1.1.1", "DISCOURSE_IS_ASSET_PATH" => 1)

      status, _ = middleware.call(env1)
      expect(status).to eq(200)
      status, _ = middleware.call(env1)
      expect(status).to eq(200)
      status, _ = middleware.call(env1)
      expect(status).to eq(200)
      status, headers = middleware.call(env1)
      expect(status).to eq(429)
      expect(headers["Retry-After"]).to eq("10")

      env2 = env("REMOTE_ADDR" => "1.1.1.1")

      status, headers = middleware.call(env2)
      expect(status).to eq(429)
      expect(headers["Retry-After"]).to eq("10")
    end

    it "does block if rate limiter is enabled" do
      global_setting :max_reqs_per_ip_per_10_seconds, 1
      global_setting :max_reqs_per_ip_mode, "block"

      env1 = env("REMOTE_ADDR" => "1.1.1.1")
      env2 = env("REMOTE_ADDR" => "1.1.1.2")

      status, _ = middleware.call(env1)
      expect(status).to eq(200)

      status, headers = middleware.call(env1)
      expect(status).to eq(429)
      expect(headers["Retry-After"]).to eq("10")

      status, _ = middleware.call(env2)
      expect(status).to eq(200)
    end

    describe "diagnostic information" do
      it "is included when the requests-per-10-seconds limit is reached" do
        global_setting :max_reqs_per_ip_per_10_seconds, 1
        called = 0
        app =
          lambda do |_|
            called += 1
            [200, {}, ["OK"]]
          end
        env = env("REMOTE_ADDR" => "1.1.1.1")
        middleware = Middleware::RequestTracker.new(app)
        status, = middleware.call(env)
        expect(status).to eq(200)
        expect(called).to eq(1)

        env = env("REMOTE_ADDR" => "1.1.1.1")
        middleware = Middleware::RequestTracker.new(app)
        status, headers, response = middleware.call(env)
        expect(status).to eq(429)
        expect(called).to eq(1)
        expect(headers["Discourse-Rate-Limit-Error-Code"]).to eq("ip_10_secs_limit")

        expect(response.first).to eq(<<~MSG)
        Slow down, you're making too many requests.
        Please retry again in 10 seconds.
        Error code: ip_10_secs_limit.
        MSG
      end

      it "is included when the requests-per-minute limit is reached" do
        global_setting :max_reqs_per_ip_per_minute, 1
        called = 0
        app =
          lambda do |_|
            called += 1
            [200, {}, ["OK"]]
          end
        env = env("REMOTE_ADDR" => "1.1.1.1")
        middleware = Middleware::RequestTracker.new(app)
        status, = middleware.call(env)
        expect(status).to eq(200)
        expect(called).to eq(1)

        env = env("REMOTE_ADDR" => "1.1.1.1")
        middleware = Middleware::RequestTracker.new(app)
        status, headers, response = middleware.call(env)
        expect(status).to eq(429)
        expect(called).to eq(1)
        expect(headers["Discourse-Rate-Limit-Error-Code"]).to eq("ip_60_secs_limit")

        expect(response.first).to eq(<<~MSG)
        Slow down, you're making too many requests.
        Please retry again in 60 seconds.
        Error code: ip_60_secs_limit.
        MSG
      end

      it "is included when the assets-requests-per-10-seconds limit is reached" do
        global_setting :max_asset_reqs_per_ip_per_10_seconds, 1
        called = 0
        app =
          lambda do |env|
            called += 1
            env["DISCOURSE_IS_ASSET_PATH"] = true
            [200, {}, ["OK"]]
          end
        env = env("REMOTE_ADDR" => "1.1.1.1")
        middleware = Middleware::RequestTracker.new(app)
        status, = middleware.call(env)
        expect(status).to eq(200)
        expect(called).to eq(1)

        env = env("REMOTE_ADDR" => "1.1.1.1")
        middleware = Middleware::RequestTracker.new(app)
        status, headers, response = middleware.call(env)
        expect(status).to eq(429)
        expect(called).to eq(1)
        expect(headers["Discourse-Rate-Limit-Error-Code"]).to eq("ip_assets_10_secs_limit")

        expect(response.first).to eq(<<~MSG)
        Slow down, you're making too many requests.
        Please retry again in 10 seconds.
        Error code: ip_assets_10_secs_limit.
        MSG
      end
    end

    it "users with high enough trust level are not rate limited per ip" do
      global_setting :max_reqs_per_ip_per_minute, 1
      global_setting :skip_per_ip_rate_limit_trust_level, 3

      envs =
        3.times.map do |n|
          user = Fabricate(:user, trust_level: 3)
          token = UserAuthToken.generate!(user_id: user.id)
          cookie =
            create_auth_cookie(
              token: token.unhashed_auth_token,
              user_id: user.id,
              trust_level: user.trust_level,
              issued_at: 5.minutes.ago,
            )
          env("HTTP_COOKIE" => "_t=#{cookie}", "REMOTE_ADDR" => "1.1.1.1")
        end

      called = 0
      app =
        lambda do |env|
          called += 1
          [200, {}, ["OK"]]
        end
      envs.each do |env|
        middleware = Middleware::RequestTracker.new(app)
        status, = middleware.call(env)
        expect(status).to eq(200)
      end
      expect(called).to eq(3)

      envs.each do |env|
        middleware = Middleware::RequestTracker.new(app)
        status, headers, response = middleware.call(env)
        expect(status).to eq(429)
        expect(headers["Discourse-Rate-Limit-Error-Code"]).to eq("user_60_secs_limit")

        expect(response.first).to eq(<<~MSG)
        Slow down, you're making too many requests.
        Please retry again in 60 seconds.
        Error code: user_60_secs_limit.
        MSG
      end

      expect(called).to eq(3)
    end

    it "falls back to IP rate limiting if the cookie is too old" do
      unfreeze_time
      global_setting :max_reqs_per_ip_per_minute, 1
      global_setting :skip_per_ip_rate_limit_trust_level, 3
      user = Fabricate(:user, trust_level: 3)
      token = UserAuthToken.generate!(user_id: user.id)
      cookie =
        create_auth_cookie(
          token: token.unhashed_auth_token,
          user_id: user.id,
          trust_level: user.trust_level,
          issued_at: 5.minutes.ago,
        )
      env = env("HTTP_COOKIE" => "_t=#{cookie}", "REMOTE_ADDR" => "1.1.1.1")

      called = 0

      app =
        lambda do |_|
          called += 1
          [200, {}, ["OK"]]
        end

      freeze_time(12.minutes.from_now) do
        middleware = Middleware::RequestTracker.new(app)
        status, = middleware.call(env)
        expect(status).to eq(200)

        middleware = Middleware::RequestTracker.new(app)
        status, headers, response = middleware.call(env)
        expect(status).to eq(429)
        expect(headers["Discourse-Rate-Limit-Error-Code"]).to eq("ip_60_secs_limit")

        expect(response.first).to eq(<<~MSG)
        Slow down, you're making too many requests.
        Please retry again in 60 seconds.
        Error code: ip_60_secs_limit.
        MSG
      end
    end

    it "falls back to IP rate limiting if the cookie is tampered with" do
      unfreeze_time
      global_setting :max_reqs_per_ip_per_minute, 1
      global_setting :skip_per_ip_rate_limit_trust_level, 3
      user = Fabricate(:user, trust_level: 3)
      token = UserAuthToken.generate!(user_id: user.id)
      cookie =
        create_auth_cookie(
          token: token.unhashed_auth_token,
          user_id: user.id,
          trust_level: user.trust_level,
          issued_at: Time.zone.now,
        )
      cookie = swap_2_different_characters(cookie)
      env = env("HTTP_COOKIE" => "_t=#{cookie}", "REMOTE_ADDR" => "1.1.1.1")

      called = 0
      app =
        lambda do |_|
          called += 1
          [200, {}, ["OK"]]
        end

      middleware = Middleware::RequestTracker.new(app)
      status, = middleware.call(env)
      expect(status).to eq(200)

      middleware = Middleware::RequestTracker.new(app)
      status, headers, response = middleware.call(env)
      expect(status).to eq(429)
      expect(headers["Discourse-Rate-Limit-Error-Code"]).to eq("ip_60_secs_limit")

      expect(response.first).to eq(<<~MSG)
      Slow down, you're making too many requests.
      Please retry again in 60 seconds.
      Error code: ip_60_secs_limit.
      MSG
    end

    context "for `add_request_rate_limiter` plugin API" do
      after { described_class.reset_rate_limiters_stack }

      it "can be used to add a custom rate limiter" do
        global_setting :max_reqs_per_ip_per_minute, 1

        plugin = Plugin::Instance.new

        plugin.add_request_rate_limiter(
          identifier: :crawlers,
          key: ->(_request) { "crawlers" },
          activate_when: ->(request) { request.user_agent =~ /crawler/ },
        )

        env1 = env("HTTP_USER_AGENT" => "some crawler")

        called = 0

        app =
          lambda do |_|
            called += 1
            [200, {}, ["OK"]]
          end

        middleware = Middleware::RequestTracker.new(app)
        status, = middleware.call(env1)
        expect(status).to eq(200)

        middleware = Middleware::RequestTracker.new(app)
        status, headers, response = middleware.call(env1)
        expect(status).to eq(429)
        expect(headers["Discourse-Rate-Limit-Error-Code"]).to eq("crawlers_60_secs_limit")

        expect(response.first).to eq(<<~MSG)
        Slow down, you're making too many requests.
        Please retry again in 60 seconds.
        Error code: crawlers_60_secs_limit.
        MSG
      end
    end
  end

  describe "callbacks" do
    def app(result, sql_calls: 0, redis_calls: 0)
      lambda do |env|
        sql_calls.times { User.where(id: -100).pluck(:id) }
        redis_calls.times { Discourse.redis.get("x") }
        yield if block_given?
        result
      end
    end

    let(:logger) do
      ->(env, data) do
        @env = env
        @data = data
      end
    end

    before { Middleware::RequestTracker.register_detailed_request_logger(logger) }

    after { Middleware::RequestTracker.unregister_detailed_request_logger(logger) }

    it "can report data from anon cache" do
      Middleware::AnonymousCache.enable_anon_cache

      cache = Middleware::AnonymousCache.new(app([200, {}, ["i am a thing"]]))
      tracker = Middleware::RequestTracker.new(cache)

      uri = "/path?#{SecureRandom.hex}"

      request_params = { "a" => "b", "action" => "bob", "controller" => "jane" }

      tracker.call(
        env(
          "REQUEST_URI" => uri,
          "ANON_CACHE_DURATION" => 60,
          "action_dispatch.request.parameters" => request_params,
        ),
      )
      expect(@data[:cache]).to eq("skip")

      tracker.call(
        env(
          "REQUEST_URI" => uri,
          "ANON_CACHE_DURATION" => 60,
          "action_dispatch.request.parameters" => request_params,
        ),
      )
      expect(@data[:cache]).to eq("store")

      tracker.call(env("REQUEST_URI" => uri, "ANON_CACHE_DURATION" => 60))
      expect(@data[:cache]).to eq("true")

      # not allowlisted
      request_params.delete("a")

      expect(@env["action_dispatch.request.parameters"]).to eq(request_params)
    end

    it "can correctly log detailed data" do
      global_setting :enable_performance_http_headers, true

      # ensure pg is warmed up with the select 1 query
      User.where(id: -100).pluck(:id)

      freeze_time
      start = Time.now.to_f

      freeze_time 1.minute.from_now

      tracker = Middleware::RequestTracker.new(app([200, {}, []], sql_calls: 2, redis_calls: 2))

      _, headers, _ =
        tracker.call(
          env(
            "HTTP_X_REQUEST_START" => "t=#{start}",
            Middleware::ProcessingRequest::REQUEST_QUEUE_SECONDS_ENV_KEY => 60,
          ),
        )

      expect(@data[:queue_seconds]).to eq(60)
      expect(@data[:user_agent]).to include("Chrome/41.0.2228.0")

      timing = @data[:timing]
      expect(timing[:total_duration]).to be > 0

      expect(timing[:sql][:duration]).to be > 0
      expect(timing[:sql][:calls]).to eq 2

      expect(timing[:redis][:duration]).to be > 0
      expect(timing[:redis][:calls]).to eq 2

      expect(headers["X-Queue-Time"]).to eq("60.000000")

      expect(headers["X-Redis-Calls"]).to eq("2")
      expect(headers["X-Redis-Time"].to_f).to be > 0

      expect(headers["X-Sql-Calls"]).to eq("2")
      expect(headers["X-Sql-Time"].to_f).to be > 0

      expect(headers["X-Runtime"].to_f).to be > 0
    end

    it "correctly logs GC stats when `instrument_gc_stat_per_request` site setting has been enabled" do
      tracker =
        Middleware::RequestTracker.new(
          app([200, {}, []]) do
            GC.start(full_mark: true) # Major GC
            GC.start(full_mark: false) # Minor GC
          end,
        )

      tracker.call(env)

      expect(@data[:timing][:gc]).to eq(nil)

      SiteSetting.instrument_gc_stat_per_request = true

      tracker =
        Middleware::RequestTracker.new(
          app([200, {}, []]) do
            GC.start(full_mark: true) # Major GC
            GC.start(full_mark: false) # Minor GC
          end,
        )

      tracker.call(env)

      expect(@data[:timing][:gc][:time]).to be > 0.0
      expect(@data[:timing][:gc][:major_count]).to eq(1)
      expect(@data[:timing][:gc][:minor_count]).to eq(1)
    end

    it "can correctly log messagebus request types" do
      tracker = Middleware::RequestTracker.new(app([200, {}, []]))

      tracker.call(env(path: "/message-bus/abcde/poll"))
      expect(@data[:is_background]).to eq(true)
      expect(@data[:background_type]).to eq("message-bus")

      tracker.call(env(path: "/message-bus/abcde/poll?dlp=t"))
      expect(@data[:is_background]).to eq(true)
      expect(@data[:background_type]).to eq("message-bus-dlp")

      tracker.call(env("HTTP_DONT_CHUNK" => "True", :path => "/message-bus/abcde/poll"))
      expect(@data[:is_background]).to eq(true)
      expect(@data[:background_type]).to eq("message-bus-dontchunk")
    end
  end

  describe "error handling" do
    let(:fake_logger) { FakeLogger.new }

    before { Rails.logger.broadcast_to(fake_logger) }

    after { Rails.logger.stop_broadcasting_to(fake_logger) }

    it "logs requests even if they cause exceptions" do
      app = lambda { |env| raise RateLimiter::LimitExceeded, 1 }
      tracker = Middleware::RequestTracker.new(app)
      expect { tracker.call(env) }.to raise_error(RateLimiter::LimitExceeded)

      CachedCounting.flush
      expect(ApplicationRequest.stats["http_total_total"]).to eq(1)
      expect(fake_logger.warnings).to be_empty
    end
  end

  describe "session engagement tracking via /srv/se" do
    def engagement_env(body_hash, extra = {})
      env(
        {
          :path => "/srv/se",
          "HTTP_HOST" => "test.localhost",
          "REQUEST_METHOD" => "POST",
          "CONTENT_TYPE" => "application/json",
          "rack.input" => StringIO.new(JSON.generate(body_hash)),
        }.merge(extra),
      )
    end

    let(:same_origin) { { "HTTP_ORIGIN" => "http://test.localhost" } }
    let(:payload) do
      {
        session_id: "sess-1",
        mouse_move_events: 12,
        click_events: 3,
        key_events: 5,
        scroll_events: 7,
        touch_events: 0,
        back_forward_events: 1,
        engaged_seconds: 420,
        time_to_first_interaction_ms: 800,
      }
    end

    it "returns 204 and inserts the row for a same-origin request" do
      middleware = Middleware::RequestTracker.new(lambda { |_env| [200, {}, ["OK"]] })

      expect {
        status, = middleware.call(engagement_env(payload, same_origin))
        expect(status).to eq(204)
      }.to change { BrowserPageviewSessionEngagement.count }.by(1)

      row = BrowserPageviewSessionEngagement.find_by(session_id: "sess-1")
      expect(row.mouse_move_events).to eq(12)
      expect(row.back_forward_events).to eq(1)
      expect(row.engaged_seconds).to eq(420)
      expect(row.time_to_first_interaction_ms).to eq(800)
    end

    it "updates the existing row on a later snapshot for the same session" do
      middleware = Middleware::RequestTracker.new(lambda { |_env| [200, {}, ["OK"]] })
      middleware.call(engagement_env(payload, same_origin))

      later = payload.merge(mouse_move_events: 40, engaged_seconds: 900)

      expect { middleware.call(engagement_env(later, same_origin)) }.not_to change {
        BrowserPageviewSessionEngagement.count
      }

      row = BrowserPageviewSessionEngagement.find_by(session_id: "sess-1")
      expect(row.mouse_move_events).to eq(40)
      expect(row.engaged_seconds).to eq(900)
    end

    it "returns 403 and writes nothing for a cross-origin request" do
      middleware = Middleware::RequestTracker.new(lambda { |_env| [200, {}, ["OK"]] })

      expect {
        status, = middleware.call(engagement_env(payload, "HTTP_ORIGIN" => "https://evil.example"))
        expect(status).to eq(403)
      }.not_to change { BrowserPageviewSessionEngagement.count }
    end

    it "handles a malformed JSON body without writing a row" do
      middleware = Middleware::RequestTracker.new(lambda { |_env| [200, {}, ["OK"]] })

      expect {
        status, =
          middleware.call(engagement_env({}, same_origin).merge("rack.input" => StringIO.new("x")))
        expect(status).to eq(204)
      }.not_to change { BrowserPageviewSessionEngagement.count }
    end

    it "ignores a parseable JSON body that is not an object" do
      middleware = Middleware::RequestTracker.new(lambda { |_env| [200, {}, ["OK"]] })

      expect {
        status, =
          middleware.call(
            engagement_env({}, same_origin).merge("rack.input" => StringIO.new("[1,2,3]")),
          )
        expect(status).to eq(204)
      }.not_to change { BrowserPageviewSessionEngagement.count }
    end

    it "coerces string and float metric values to integers" do
      middleware = Middleware::RequestTracker.new(lambda { |_env| [200, {}, ["OK"]] })

      middleware.call(
        engagement_env(payload.merge(click_events: "9", engaged_seconds: 1234.9), same_origin),
      )

      expect(BrowserPageviewSessionEngagement.find_by(session_id: "sess-1")).to have_attributes(
        click_events: 9,
        engaged_seconds: 1234,
      )
    end

    it "treats a null or blank time to first interaction as null rather than zero" do
      middleware = Middleware::RequestTracker.new(lambda { |_env| [200, {}, ["OK"]] })

      [nil, ""].each do |value|
        middleware.call(
          engagement_env(payload.merge(time_to_first_interaction_ms: value), same_origin),
        )

        expect(
          BrowserPageviewSessionEngagement.find_by(
            session_id: "sess-1",
          ).time_to_first_interaction_ms,
        ).to be_nil
      end
    end

    it "discards malformed-but-parseable payloads instead of raising in the deferred write" do
      middleware = Middleware::RequestTracker.new(lambda { |_env| [200, {}, ["OK"]] })

      [
        payload.merge(session_id: 123),
        payload.merge(mouse_move_events: { "x" => 1 }),
      ].each do |malformed|
        expect {
          status, = middleware.call(engagement_env(malformed, same_origin))
          expect(status).to eq(204)
        }.not_to change { BrowserPageviewSessionEngagement.count }
      end
    end

    it "clamps out-of-range values instead of discarding the payload" do
      middleware = Middleware::RequestTracker.new(lambda { |_env| [200, {}, ["OK"]] })

      middleware.call(
        engagement_env(
          payload.merge(
            mouse_move_events: 9_999_999_999,
            time_to_first_interaction_ms: 3_781_140_981,
          ),
          same_origin,
        ),
      )

      expect(BrowserPageviewSessionEngagement.find_by(session_id: "sess-1")).to have_attributes(
        mouse_move_events: BrowserPageviewSessionEngagement::MAX_COLUMN_VALUE,
        time_to_first_interaction_ms: nil,
      )
    end

    it "clamps engaged seconds to the configured maximum" do
      SiteSetting.browser_pageview_max_engaged_seconds = 60
      middleware = Middleware::RequestTracker.new(lambda { |_env| [200, {}, ["OK"]] })

      middleware.call(engagement_env(payload.merge(engaged_seconds: 5000), same_origin))

      expect(BrowserPageviewSessionEngagement.find_by(session_id: "sess-1").engaged_seconds).to eq(
        60,
      )
    end

    it "writes nothing when the database is in readonly mode" do
      Discourse.stubs(:pg_readonly_mode?).returns(true)
      middleware = Middleware::RequestTracker.new(lambda { |_env| [200, {}, ["OK"]] })

      expect {
        status, = middleware.call(engagement_env(payload, same_origin))
        expect(status).to eq(204)
      }.not_to change { BrowserPageviewSessionEngagement.count }
    end
  end
end
