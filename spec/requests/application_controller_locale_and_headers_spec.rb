# frozen_string_literal: true

RSpec.describe ApplicationController do
  fab!(:user)

  describe "set_locale" do
    # Using /bootstrap.json because it returns a locale-dependent value
    def headers(locale)
      { HTTP_ACCEPT_LANGUAGE: locale }
    end

    def main_locale_scripts(body)
      Nokogiri::HTML5
        .parse(body)
        .css('script[src*="extra-locales/"]')
        .filter_map do |script|
          script.attributes["src"].to_s[%r{extra-locales/[^/]+/([^/]+)/main.js}, 1]
        end
    end

    context "with language selection disabled" do
      context "when accept-language header differs from default locale" do
        before do
          SiteSetting.allowed_user_locales = ""
          SiteSetting.default_locale = "en"
        end

        context "with an anonymous user" do
          it "uses the default locale" do
            get "/latest", headers: headers("fr")
            expect(response.status).to eq(200)
            expect(main_locale_scripts(response.body)).to contain_exactly("en")
          end
        end

        context "with a logged in user" do
          fab!(:french_user) { Fabricate(:user, locale: :fr) }

          it "uses the default locale" do
            sign_in(french_user)

            get "/latest", headers: headers("fr")
            expect(response.status).to eq(200)
            expect(main_locale_scripts(response.body)).to contain_exactly("en")
          end
        end
      end
    end

    context "with set_locale_from_accept_language_header enabled" do
      context "when accept-language header differs from default locale" do
        before do
          SiteSetting.allowed_user_locales = "all"
          SiteSetting.set_locale_from_accept_language_header = true
          SiteSetting.default_locale = "en"
        end

        context "with an anonymous user" do
          it "uses the locale from the headers" do
            get "/latest", headers: headers("fr")
            expect(response.status).to eq(200)
            expect(main_locale_scripts(response.body)).to contain_exactly("fr")
          end

          it "doesn't leak after requests" do
            get "/latest", headers: headers("fr")
            expect(response.status).to eq(200)
            expect(main_locale_scripts(response.body)).to contain_exactly("fr")
            expect(I18n.locale.to_s).to eq(SiteSettings::DefaultsProvider::DEFAULT_LOCALE)
          end
        end

        context "with a logged in user" do
          let(:user) { Fabricate(:user, locale: :fr) }

          before { sign_in(user) }

          it "uses the user's preferred locale" do
            get "/latest", headers: headers("fr")
            expect(response.status).to eq(200)
            expect(main_locale_scripts(response.body)).to contain_exactly("fr")
          end

          it "serves a 404 page in the preferred locale" do
            get "/missingroute", headers: headers("fr")
            expect(response.status).to eq(404)
            expect(response.body).to include(
              # converts non-breaking space to &nbsp;
              ActionController::Base.helpers.sanitize(
                I18n.t("page_not_found.title", locale: :fr),
                tags: %w[a],
                attributes: %w[href class target rel],
              ),
            )
          end

          it "serves a RenderEmpty page in the preferred locale" do
            get "/u/#{user.username}/preferences/interface"
            expect(response.status).to eq(200)
            expect(main_locale_scripts(response.body)).to contain_exactly("fr")
          end
        end
      end

      context "when the preferred locale includes a region" do
        it "returns the locale and region separated by an underscore" do
          SiteSetting.allowed_user_locales = "all"
          SiteSetting.set_locale_from_accept_language_header = true
          SiteSetting.default_locale = "en"

          get "/latest", headers: headers("zh-CN")
          expect(response.status).to eq(200)
          expect(main_locale_scripts(response.body)).to contain_exactly("zh_CN")
        end
      end

      context "when accept-language header is not set" do
        it "uses the site default locale" do
          SiteSetting.allowed_user_locales = "all"
          SiteSetting.default_locale = "en"

          get "/latest", headers: headers("")
          expect(response.status).to eq(200)
          expect(main_locale_scripts(response.body)).to contain_exactly("en")
        end
      end
    end

    context "with a logged in user whose interface language differs from the default locale" do
      let(:user) { Fabricate(:user, locale: :ja) }

      before do
        SiteSetting.allowed_user_locales = "all"
        SiteSetting.default_locale = "en"
        sign_in(user)
      end

      it "serves the whole not-found page, including the title, in the user's locale" do
        get "/missingroute"
        expect(response.status).to eq(404)

        # the body is rendered in the user's interface language...
        expect(response.body).to include(I18n.t("page_not_found.home", locale: :ja))
        expect(response.body).to include(I18n.t("page_not_found.search_title", locale: :ja))

        # ...and so is the <h1> title
        expect(response.body).to include(
          ActionController::Base.helpers.sanitize(
            I18n.t("page_not_found.title", locale: :ja),
            tags: %w[a],
            attributes: %w[href class target rel],
          ),
        )
      end

      it "serves the forbidden page title in the user's locale" do
        SiteSetting.detailed_404 = true
        private_category = Fabricate(:private_category, group: Fabricate(:group))

        get "/c/#{private_category.slug}/l/latest"
        expect(response.status).to eq(403)
        expect(response.body).to include(I18n.t("page_forbidden.title", locale: :ja))
      end

      it "serves the SPA-injected error panel (JSON extras) in the user's locale" do
        private_category = Fabricate(:private_category, group: Fabricate(:group))
        private_topic = Fabricate(:topic, category: private_category)

        get "/t/#{private_topic.slug}/#{private_topic.id}.json"
        expect(response.status).to eq(404)

        extras = response.parsed_body["extras"]
        expect(extras["title"]).to eq(I18n.t("page_not_found.page_title", locale: :ja))
        expect(extras["html"]).to include(I18n.t("page_not_found.title", locale: :ja))
      end
    end

    context "with set_locale_from_cookie enabled" do
      context "when cookie locale differs from default locale" do
        before do
          SiteSetting.allowed_user_locales = "all"
          SiteSetting.set_locale_from_cookie = true
          SiteSetting.default_locale = "en"
        end

        context "with an anonymous user" do
          it "uses the locale from the cookie" do
            get "/latest", headers: { Cookie: "locale=es" }
            expect(response.status).to eq(200)
            expect(main_locale_scripts(response.body)).to contain_exactly("es")
            expect(I18n.locale.to_s).to eq(SiteSettings::DefaultsProvider::DEFAULT_LOCALE) # doesn't leak after requests
          end
        end

        context "when the preferred locale includes a region" do
          it "returns the locale and region separated by an underscore" do
            get "/latest", headers: { Cookie: "locale=zh-CN" }
            expect(response.status).to eq(200)
            expect(main_locale_scripts(response.body)).to contain_exactly("zh_CN")
          end
        end
      end

      context "when locale cookie is not set" do
        it "uses the site default locale" do
          SiteSetting.allowed_user_locales = "all"
          SiteSetting.default_locale = "en"

          get "/latest", headers: { Cookie: "" }
          expect(response.status).to eq(200)
          expect(main_locale_scripts(response.body)).to contain_exactly("en")
        end
      end
    end

    context "with the language switcher enabled and set_locale_from_cookie disabled" do
      before do
        SiteSetting.allowed_user_locales = "all"
        SiteSetting.default_locale = "en"
        SiteSetting.set_locale_from_cookie = false
        SiteSetting.content_localization_supported_locales = "es|fr"
        SiteSetting.content_localization_enabled = true
        SiteSetting.content_localization_language_switcher = "all"
      end

      context "with an anonymous user" do
        it "uses the locale from the cookie" do
          get "/latest", headers: { Cookie: "locale=es" }
          expect(response.status).to eq(200)
          expect(main_locale_scripts(response.body)).to contain_exactly("es")
        end

        it "ignores a locale the site has not configured" do
          get "/latest", headers: { Cookie: "locale=ja" }
          expect(response.status).to eq(200)
          expect(main_locale_scripts(response.body)).to contain_exactly("en")
        end

        it "ignores the cookie once the switcher is turned off" do
          SiteSetting.content_localization_language_switcher = "none"

          get "/latest", headers: { Cookie: "locale=es" }
          expect(response.status).to eq(200)
          expect(main_locale_scripts(response.body)).to contain_exactly("en")
        end
      end

      context "with a logged-in user" do
        fab!(:user) { Fabricate(:user, locale: "fr") }

        it "ignores the cookie and uses the user's preference" do
          sign_in(user)
          # Set through the jar rather than a Cookie header, which would drop the auth cookie.
          cookies[:locale] = "es"

          get "/latest"
          expect(response.status).to eq(200)
          expect(main_locale_scripts(response.body)).to contain_exactly("fr")
        end
      end
    end

    context "with set_locale_from_param" do
      context "when param locale differs from default locale" do
        before do
          SiteSetting.allowed_user_locales = "all"
          SiteSetting.default_locale = "en"
        end

        context "with an anonymous user" do
          it "uses the locale from the param" do
            SiteSetting.set_locale_from_param = true

            get "/latest?tl=es"
            expect(response.status).to eq(200)
            expect(main_locale_scripts(response.body)).to contain_exactly("es")
            expect(I18n.locale.to_s).to eq(SiteSettings::DefaultsProvider::DEFAULT_LOCALE) # doesn't leak after requests
          end

          it "sets a cookie with the locale from the param for persistence" do
            SiteSetting.set_locale_from_param = false
            SiteSetting.set_locale_from_cookie = false
            get "/latest?tl=ja"
            expect(response.status).to eq(200)
            expect(response.cookies["locale"]).to eq(nil)

            SiteSetting.set_locale_from_param = true
            SiteSetting.set_locale_from_cookie = false
            get "/latest?tl=ja"
            expect(response.status).to eq(200)
            expect(response.cookies["locale"]).to eq(nil)

            SiteSetting.set_locale_from_param = true
            SiteSetting.set_locale_from_cookie = true
            get "/latest?tl=ja"
            expect(response.status).to eq(200)
            expect(response.cookies["locale"]).to eq("ja")
          end

          it "does not set a cookie for invalid locales" do
            SiteSetting.set_locale_from_param = true
            SiteSetting.set_locale_from_cookie = true

            get "/latest?tl=invalid_locale"
            expect(response.status).to eq(200)
            expect(response.cookies["locale"]).to be_nil
          end

          it "persists locale across requests via cookie" do
            SiteSetting.set_locale_from_param = true
            SiteSetting.set_locale_from_cookie = true

            get "/latest?tl=ja"
            expect(response.status).to eq(200)
            expect(response.cookies["locale"]).to eq("ja")
            expect(main_locale_scripts(response.body)).to contain_exactly("ja")

            # next request without tl parameter should use the cookie
            get "/latest", headers: { Cookie: "locale=ja" }
            expect(response.status).to eq(200)
            expect(main_locale_scripts(response.body)).to contain_exactly("ja")
          end
        end

        context "with a logged-in user" do
          fab!(:user) { Fabricate(:user, locale: "de") }

          it "ignores the tl parameter and uses user's preference" do
            sign_in(user)
            get "/latest?tl=es"
            expect(response.status).to eq(200)
            expect(main_locale_scripts(response.body)).to contain_exactly("de")
            expect(response.cookies["locale"]).to be_nil
          end
        end

        context "when the preferred locale includes a region" do
          it "returns the locale and region separated by an underscore" do
            SiteSetting.set_locale_from_param = true

            get "/latest?tl=zh-CN"
            expect(response.status).to eq(200)
            expect(main_locale_scripts(response.body)).to contain_exactly("zh_CN")
          end
        end
      end

      context "when locale param is not set" do
        it "uses the site default locale" do
          SiteSetting.allowed_user_locales = "all"
          SiteSetting.default_locale = "en"

          get "/latest"
          expect(response.status).to eq(200)
          expect(main_locale_scripts(response.body)).to contain_exactly("en")
        end
      end
    end
  end

  describe "vary header" do
    it "includes Vary:Accept on all requests where format is not explicit" do
      # Rails varies on both headers used for format negotiation
      get "/latest", headers: { "Accept" => "application/json" }
      expect(response.status).to eq(200)
      expect(response.headers["Vary"]).to eq("Accept, X-Requested-With")

      get "/latest"
      expect(response.status).to eq(200)
      expect(response.headers["Vary"]).to eq("Accept, X-Requested-With")

      # Not needed, because the path 'format' parameter overrides the Accept header
      get "/latest.json"
      expect(response.status).to eq(200)
      expect(response.headers["Vary"]).to eq(nil)
    end
  end

  it "renders RecordInvalid errors in the user's preferred locale" do
    SiteSetting.allowed_user_locales = "all"
    sign_in(Fabricate(:admin, locale: "de"))

    post "/admin/customize/watched_words.json", params: { action_key: "block", words: ["a" * 101] }

    expect(response.status).to eq(422)
    expect(response.parsed_body["error_type"]).to eq("record_invalid")
    expect(response.parsed_body["errors"].first).to include(
      I18n.t("errors.messages.too_long", count: 100, locale: :de),
    )
  end

  describe "Discourse-Rate-Limit-Error-Code header" do
    fab!(:admin)

    before { RateLimiter.enable }

    it "is included when API key is rate limited" do
      global_setting :max_admin_api_reqs_per_minute, 1
      api_key = ApiKey.create!(user_id: admin.id).key
      get "/latest.json", headers: { "Api-Key": api_key, "Api-Username": admin.username }
      expect(response.status).to eq(200)

      get "/latest.json", headers: { "Api-Key": api_key, "Api-Username": admin.username }
      expect(response.status).to eq(429)
      expect(response.headers["Discourse-Rate-Limit-Error-Code"]).to eq("admin_api_key_rate_limit")
    end

    it "is included when user API key is rate limited" do
      global_setting :max_user_api_reqs_per_minute, 1
      user_api_key = UserApiKey.create!(user_id: admin.id)
      user_api_key.scopes =
        UserApiKeyScope.all_scopes.keys.map do |name|
          UserApiKeyScope.create!(name: name, user_api_key_id: user_api_key.id)
        end
      user_api_key.save!

      get "/session/current.json", headers: { "User-Api-Key": user_api_key.key }
      expect(response.status).to eq(200)

      get "/session/current.json", headers: { "User-Api-Key": user_api_key.key }
      expect(response.status).to eq(429)
      expect(response.headers["Discourse-Rate-Limit-Error-Code"]).to eq(
        "user_api_key_limiter_60_secs",
      )

      global_setting :max_user_api_reqs_per_minute, 100
      global_setting :max_user_api_reqs_per_day, 1

      get "/session/current.json", headers: { "User-Api-Key": user_api_key.key }
      expect(response.status).to eq(429)
      expect(response.headers["Discourse-Rate-Limit-Error-Code"]).to eq(
        "user_api_key_limiter_1_day",
      )
    end
  end

  describe "crawlers in slow_down_crawler_user_agents site setting" do
    before do
      Fabricate(:admin) # to prevent redirect to the wizard
      RateLimiter.enable

      SiteSetting.slow_down_crawler_rate = 128
      SiteSetting.slow_down_crawler_user_agents = "badcrawler|problematiccrawler"
    end

    it "are rate limited" do
      now = Time.zone.now
      freeze_time now

      get "/", headers: { "HTTP_USER_AGENT" => "iam badcrawler" }
      expect(response.status).to eq(200)
      get "/", headers: { "HTTP_USER_AGENT" => "iam badcrawler" }
      expect(response.status).to eq(429)
      expect(response.headers["Retry-After"]).to eq("128")

      get "/", headers: { "HTTP_USER_AGENT" => "iam problematiccrawler" }
      expect(response.status).to eq(200)
      get "/", headers: { "HTTP_USER_AGENT" => "iam problematiccrawler" }
      expect(response.status).to eq(429)
      expect(response.headers["Retry-After"]).to eq("128")

      freeze_time now + 100.seconds
      get "/", headers: { "HTTP_USER_AGENT" => "iam badcrawler" }
      expect(response.status).to eq(429)
      expect(response.headers["Retry-After"]).to eq("28")

      get "/", headers: { "HTTP_USER_AGENT" => "iam problematiccrawler" }
      expect(response.status).to eq(429)
      expect(response.headers["Retry-After"]).to eq("28")

      freeze_time now + 150.seconds
      get "/", headers: { "HTTP_USER_AGENT" => "iam badcrawler" }
      expect(response.status).to eq(200)

      get "/", headers: { "HTTP_USER_AGENT" => "iam problematiccrawler" }
      expect(response.status).to eq(200)
    end

    context "with anonymous caching" do
      before do
        global_setting :anon_cache_store_threshold, 1
        Middleware::AnonymousCache.enable_anon_cache
      end

      it "don't bypass crawler rate limits" do
        get "/", headers: { "HTTP_USER_AGENT" => "iam badcrawler" }
        expect(response.status).to eq(200)

        get "/", headers: { "HTTP_USER_AGENT" => "iam badcrawler" }
        expect(response.status).to eq(429)
      end
    end
  end

  describe "#banner_json" do
    let(:admin) { Fabricate(:admin) }
    let(:user) { Fabricate(:user) }

    fab!(:banner_topic)
    fab!(:p1) { Fabricate(:post, topic: banner_topic, raw: "A banner topic") }

    before do
      admin # to skip welcome wizard at home page `/`
    end

    context "with login_required" do
      before { SiteSetting.login_required = true }

      it "does not include banner info for anonymous users" do
        get "/login"

        expect(response.body).to have_tag("script#data-preloaded") do |element|
          json = JSON.parse(element.current_scope.text)
          expect(json["banner"]).to eq("{}")
        end
      end

      it "includes banner info for logged-in users" do
        sign_in(user)
        get "/"

        expect(response.body).to have_tag("script#data-preloaded") do |element|
          json = JSON.parse(element.current_scope.text)
          expect(JSON.parse(json["banner"])["html"]).to eq("<p>A banner topic</p>")
        end
      end
    end

    context "with login not required" do
      before { SiteSetting.login_required = false }

      it "does include banner info for anonymous users" do
        get "/login"

        expect(response.body).to have_tag("script#data-preloaded") do |element|
          json = JSON.parse(element.current_scope.text)
          expect(JSON.parse(json["banner"])["html"]).to eq("<p>A banner topic</p>")
        end
      end
    end

    context "with content localization enabled" do
      def banner_html
        preloaded = Nokogiri::HTML5.fragment(response.body).css("#data-preloaded").first
        JSON.parse(JSON.parse(preloaded.text)["banner"])["html"]
      end

      before do
        SiteSetting.allowed_user_locales = "all"
        SiteSetting.set_locale_from_cookie = true
        SiteSetting.content_localization_enabled = true
        SiteSetting.login_required = false
        p1.update!(locale: "en")
        p1.topic.update!(locale: "en")
        Fabricate(:post_localization, post: p1, locale: "de", cooked: "<p>German banner</p>")
        Fabricate(:post_localization, post: p1, locale: "zh_CN", cooked: "<p>Chinese banner</p>")
        ApplicationLayoutPreloader.banner_json_cache.clear
      end

      it "caches banner separately per locale to prevent cache poisoning" do
        get "/login", headers: { Cookie: "locale=de" }
        expect(banner_html).to eq("<p>German banner</p>")

        get "/login", headers: { Cookie: "locale=zh_CN" }
        expect(banner_html).to eq("<p>Chinese banner</p>")

        get "/login"
        expect(banner_html).to eq("<p>A banner topic</p>")
      end
    end
  end

  describe "Early hint header" do
    before { global_setting :cdn_url, "https://cdn.example.com/something" }

    it "is not included by default" do
      get "/latest"
      expect(response.status).to eq(200)
      expect(response.headers["Link"].to_s).not_to include("rel=preconnect", 'rel="preload"')
    end

    context "when in preconnect mode" do
      before { global_setting :early_hint_header_mode, "preconnect" }

      it "includes the preconnect hint" do
        get "/latest"
        expect(response.status).to eq(200)
        expect(response.headers["Link"]).to include("<https://cdn.example.com>; rel=preconnect")
        expect(response.headers["Link"]).not_to include("rel=preload")
      end

      it "can use a different header" do
        global_setting :early_hint_header_name, "X-Discourse-Early-Hint"
        get "/latest"
        expect(response.status).to eq(200)
        expect(response.headers["X-Discourse-Early-Hint"]).to include(
          "<https://cdn.example.com>; rel=preconnect",
        )
        expect(response.headers["Link"].to_s).not_to include("rel=preconnect", 'rel="preload"')
      end

      it "is skipped for non-app URLs" do
        get "/latest.json"
        expect(response.status).to eq(200)
        expect(response.headers["Link"]).to eq(nil)
      end
    end

    context "when in preload mode" do
      before { global_setting :early_hint_header_mode, "preload" }

      it "includes the preload hint" do
        get "/latest"
        expect(response.status).to eq(200)
        expect(response.headers["Link"]).to include('.js>; rel="preload"')
        expect(response.headers["Link"]).to include('.css?__ws=test.localhost>; rel="preload"')
      end
    end
  end

  describe "preloading data" do
    def preloaded_json
      JSON.parse(Nokogiri::HTML5.fragment(response.body).css("script#data-preloaded").first.text)
    end

    context "when user is anon" do
      it "preloads the relevant JSON data" do
        get "/latest"
        expect(response.status).to eq(200)
        expect(preloaded_json.keys).to match_array(
          [
            "site",
            "siteSettings",
            "customHTML",
            "banner",
            "customEmoji",
            "isReadOnly",
            "isStaffWritesOnly",
            "activatedThemes",
            "#{TopicList.new("latest", Fabricate(:anonymous), []).preload_key}",
            "themeSiteSettingOverrides",
            "upcomingChanges",
          ],
        )
      end
    end

    context "when user is regular user" do
      fab!(:user)

      before { sign_in(user) }

      it "preloads the relevant JSON data" do
        get "/latest"
        expect(response.status).to eq(200)
        expect(preloaded_json.keys).to match_array(
          [
            "site",
            "siteSettings",
            "customHTML",
            "banner",
            "customEmoji",
            "isReadOnly",
            "isStaffWritesOnly",
            "activatedThemes",
            "#{TopicList.new("latest", Fabricate(:anonymous), []).preload_key}",
            "currentUser",
            "themeSiteSettingOverrides",
            "topicTrackingStates",
            "topicTrackingStateMeta",
            "upcomingChanges",
          ],
        )
      end
    end

    context "when user is admin" do
      fab!(:user, :admin)

      before { sign_in(user) }

      it "preloads the relevant JSON data" do
        get "/latest"
        expect(response.status).to eq(200)
        expect(preloaded_json.keys).to match_array(
          [
            "site",
            "siteSettings",
            "customHTML",
            "banner",
            "customEmoji",
            "isReadOnly",
            "isStaffWritesOnly",
            "activatedThemes",
            "#{TopicList.new("latest", Fabricate(:anonymous), []).preload_key}",
            "currentUser",
            "themeSiteSettingOverrides",
            "topicTrackingStates",
            "topicTrackingStateMeta",
            "fontMap",
            "visiblePlugins",
            "upcomingChanges",
          ],
        )
      end

      it "generates a fontMap" do
        get "/latest"
        expect(response.status).to eq(200)
        font_map = JSON.parse(preloaded_json["fontMap"])
        expect(font_map.keys).to match_array(
          DiscourseFonts.fonts.filter { |f| f[:variants].present? }.map { |f| f[:key] },
        )
      end

      it "has correctly loaded visiblePlugins" do
        get "/latest"
        expect(JSON.parse(preloaded_json["visiblePlugins"])).to eq([])
      end
    end

    describe "readonly serialization" do
      it "serializes regular readonly mode correctly" do
        Discourse.enable_readonly_mode(Discourse::USER_READONLY_MODE_KEY)

        get "/latest"
        expect(JSON.parse(preloaded_json["isReadOnly"])).to eq(true)
        expect(JSON.parse(preloaded_json["isStaffWritesOnly"])).to eq(false)
      ensure
        Discourse.disable_readonly_mode(Discourse::USER_READONLY_MODE_KEY)
      end

      it "serializes staff readonly mode correctly" do
        Discourse.enable_readonly_mode(Discourse::STAFF_WRITES_ONLY_MODE_KEY)

        get "/latest"
        expect(JSON.parse(preloaded_json["isReadOnly"])).to eq(true)
        expect(JSON.parse(preloaded_json["isStaffWritesOnly"])).to eq(true)
      ensure
        Discourse.disable_readonly_mode(Discourse::STAFF_WRITES_ONLY_MODE_KEY)
      end
    end
  end

  describe "#set_current_user_for_logs" do
    fab!(:admin)

    it "sets the X-Discourse-Username header for responses that cannot be stored" do
      sign_in(admin)

      get "/u/#{admin.username}.json"

      expect(response.status).to eq(200)
      expect(response.headers["Cache-Control"]).to include("no-store")
      expect(response.headers["X-Discourse-Username"]).to eq(admin.username)
    end

    it "sets the X-Discourse-Username header in bfcache compatibility mode" do
      # bfcache mode swaps `no-store` for `private`, which still keeps the
      # response out of any shared cache, so attribution is safe to keep.
      SiteSetting.cache_control_bfcache_compatibility = true
      sign_in(admin)

      get "/u/#{admin.username}.json"

      expect(response.status).to eq(200)
      expect(response.headers["Cache-Control"]).to eq("no-cache, private")
      expect(response.headers["X-Discourse-Username"]).to eq(admin.username)
    end

    it "sets the X-Discourse-Username header for private cached responses" do
      sign_in(admin)

      get "/manifest.webmanifest"

      expect(response.status).to eq(200)
      expect(response.headers["Cache-Control"]).to eq("max-age=60, private")
      expect(response.headers["X-Discourse-Username"]).to eq(admin.username)
    end

    it "sets the X-Discourse-Route header to the controller name and action including namespace" do
      sign_in(admin)

      get "/admin/users/#{admin.id}.json"
      expect(response.status).to eq(200)
      expect(response.headers["X-Discourse-Route"]).to eq("admin/users/show")

      get "/u/#{admin.username}.json"
      expect(response.status).to eq(200)
      expect(response.headers["X-Discourse-Route"]).to eq("users/show")
    end
  end

  describe "color definition stylesheets" do
    let!(:dark_scheme) { ColorScheme.find_by(base_scheme_id: ColorScheme::NAMES_TO_ID_MAP["Dark"]) }
    let!(:light_scheme) do
      ColorScheme.find_by(base_scheme_id: ColorScheme::NAMES_TO_ID_MAP["Solarized Light"])
    end

    before do
      Theme.find_default.update!(dark_color_scheme_id: dark_scheme.id)
      SiteSetting.interface_color_selector = "sidebar_footer"
    end

    context "when scheme cookies contain HTML" do
      it "does not add injected links to the page" do
        injected_link =
          '<link rel="modulepreload" data-plugin-name="poc" href="https://example.com/xss.js">'
        cookies[:color_scheme_id] = %(#{light_scheme.id}">#{injected_link})
        cookies[:dark_scheme_id] = %(#{dark_scheme.id}">#{injected_link})

        get "/"

        injected_links = css_select('link[rel="modulepreload"][data-plugin-name="poc"]')
        expect(injected_links).to be_empty
      end
    end

    context "with early hints" do
      before { global_setting :early_hint_header_mode, "preload" }

      it "includes stylesheet links in the header" do
        get "/"

        expect(response.headers["Link"]).to include("color_definitions_light-default")
        expect(response.headers["Link"]).to include("color_definitions_dark")
      end
    end

    context "when the default theme's scheme is the same as the site's default dark scheme" do
      before { Theme.find(SiteSetting.default_theme_id).update!(color_scheme_id: dark_scheme.id) }

      it "includes a single color stylesheet that has media=all" do
        get "/"

        color_stylesheets =
          css_select("link").select { |tag| tag[:href].include?("color_definitions") }

        expect(color_stylesheets.size).to eq(1)

        light_stylesheet = color_stylesheets.find { |tag| tag[:class] == "light-scheme" }
        expect(light_stylesheet[:media]).to eq("all")
      end
    end

    context "when light mode is forced" do
      before { cookies[:forced_color_mode] = "light" }

      it "includes a light stylesheet with media=all and a dark stylesheet with media=none" do
        get "/"

        color_stylesheets =
          css_select("link").select { |tag| tag[:href].include?("color_definitions") }

        expect(color_stylesheets.size).to eq(2)

        light_stylesheet = color_stylesheets.find { |tag| tag[:class] == "light-scheme" }
        dark_stylesheet = color_stylesheets.find { |tag| tag[:class] == "dark-scheme" }

        expect(light_stylesheet[:media]).to eq("all")
        expect(dark_stylesheet[:media]).to eq("none")
      end

      context "when the dark scheme no longer exists" do
        it "includes only a light stylesheet with media=all" do
          dark_scheme.destroy!
          get "/"

          color_stylesheets =
            css_select("link").select { |tag| tag[:href].include?("color_definitions") }

          expect(color_stylesheets.size).to eq(1)

          light_stylesheet = color_stylesheets.find { |tag| tag[:class] == "light-scheme" }

          expect(light_stylesheet[:media]).to eq("all")
        end
      end

      context "when all schemes are deleted" do
        it "includes only a light stylesheet with media=all" do
          ColorScheme.destroy_all
          get "/"

          color_stylesheets =
            css_select("link").select { |tag| tag[:href].include?("color_definitions") }

          expect(color_stylesheets.size).to eq(1)

          light_stylesheet = color_stylesheets.find { |tag| tag[:class] == "light-scheme" }

          expect(light_stylesheet[:media]).to eq("all")
        end
      end
    end

    context "when dark mode is forced" do
      before { cookies[:forced_color_mode] = "dark" }

      it "includes a light stylesheet with media=none and a dark stylesheet with media=all" do
        get "/"

        color_stylesheets =
          css_select("link").select { |tag| tag[:href].include?("color_definitions") }

        expect(color_stylesheets.size).to eq(2)

        light_stylesheet = color_stylesheets.find { |tag| tag[:class] == "light-scheme" }
        dark_stylesheet = color_stylesheets.find { |tag| tag[:class] == "dark-scheme" }

        expect(light_stylesheet[:media]).to eq("none")
        expect(dark_stylesheet[:media]).to eq("all")
      end

      context "when the dark scheme no longer exists" do
        it "includes only a light stylesheet with media=all" do
          dark_scheme.destroy!
          get "/"

          color_stylesheets =
            css_select("link").select { |tag| tag[:href].include?("color_definitions") }

          expect(color_stylesheets.size).to eq(1)

          light_stylesheet = color_stylesheets.find { |tag| tag[:class] == "light-scheme" }

          expect(light_stylesheet[:media]).to eq("all")
        end
      end

      context "when all schemes are deleted" do
        it "includes only a light stylesheet with media=all" do
          ColorScheme.destroy_all
          get "/"

          color_stylesheets =
            css_select("link").select { |tag| tag[:href].include?("color_definitions") }

          expect(color_stylesheets.size).to eq(1)

          light_stylesheet = color_stylesheets.find { |tag| tag[:class] == "light-scheme" }

          expect(light_stylesheet[:media]).to eq("all")
        end
      end
    end

    context "when color mode is automatic" do
      before { cookies[:forced_color_mode] = nil }

      it "includes a light stylesheet with media=(prefers-color-scheme: light) and a dark stylesheet with media=(prefers-color-scheme: dark)" do
        get "/"

        color_stylesheets =
          css_select("link").select { |tag| tag[:href].include?("color_definitions") }

        expect(color_stylesheets.size).to eq(2)

        light_stylesheet = color_stylesheets.find { |tag| tag[:class] == "light-scheme" }
        dark_stylesheet = color_stylesheets.find { |tag| tag[:class] == "dark-scheme" }

        expect(light_stylesheet[:media]).to eq("(prefers-color-scheme: light)")
        expect(dark_stylesheet[:media]).to eq("(prefers-color-scheme: dark)")
      end

      context "when the dark scheme no longer exists" do
        it "includes only a light stylesheet with media=all" do
          dark_scheme.destroy!
          get "/"

          color_stylesheets =
            css_select("link").select { |tag| tag[:href].include?("color_definitions") }

          expect(color_stylesheets.size).to eq(1)

          light_stylesheet = color_stylesheets.find { |tag| tag[:class] == "light-scheme" }

          expect(light_stylesheet[:media]).to eq("all")
        end
      end

      context "when all schemes are deleted" do
        it "includes only a light stylesheet with media=all" do
          ColorScheme.destroy_all
          get "/"

          color_stylesheets =
            css_select("link").select { |tag| tag[:href].include?("color_definitions") }

          expect(color_stylesheets.size).to eq(1)

          light_stylesheet = color_stylesheets.find { |tag| tag[:class] == "light-scheme" }

          expect(light_stylesheet[:media]).to eq("all")
        end
      end
    end
  end

  describe "google site verification" do
    it "is omitted by default" do
      get "/"
      expect(response.body).not_to include("google-site-verification")
    end

    it "is included when the site setting is set" do
      SiteSetting.google_site_verification_token = "verification_token"
      get "/"
      expect(response.body).to include(
        '<meta name="google-site-verification" content="verification_token">',
      )

      SiteSetting.login_required = true
      get "/"
      expect(response.body).to include(
        '<meta name="google-site-verification" content="verification_token">',
      )

      get "/", headers: { "User-Agent" => "Googlebot" }
      expect(response.body).to include(
        '<meta name="google-site-verification" content="verification_token">',
      )
    end
  end

  describe "when authorizing mini_profiler" do
    mini_profiler_stub = Class.new { def self.authorize_request = nil }

    around do |example|
      stub_const(ApplicationController, :MINI_PROFILER_CLASS, mini_profiler_stub) { example.run }
    end

    fab!(:developer) { Fabricate(:admin).tap { |u| Developer.create!(user_id: u.id) } }
    fab!(:user)
    fab!(:admin)

    before { allow(mini_profiler_stub).to receive(:authorize_request) }
    after { Developer.rebuild_cache }

    it "authorizes mini_profiler for developer user" do
      sign_in(developer)

      get "/latest"

      expect(mini_profiler_stub).to have_received(:authorize_request)
    end

    it "does not authorize mini_profiler for non-developer user" do
      sign_in(admin)

      get "/latest"

      expect(mini_profiler_stub).not_to have_received(:authorize_request)
    end

    describe "using the mini_profiler auth cookie" do
      def set_mini_profiler_auth_cookie(user, issued_at: Time.now.to_i)
        data = { user_id: user.id, issued_at: issued_at }
        jar = ActionDispatch::Cookies::CookieJar.build(ActionDispatch::TestRequest.create, {})
        jar.encrypted[:_mp_auth] = { value: data }
        cookies[:_mp_auth] = jar[:_mp_auth]
      end

      it "authorizes mini_profiler for anon user with valid cookie" do
        set_mini_profiler_auth_cookie(developer)

        get "/latest"

        expect(mini_profiler_stub).to have_received(:authorize_request)
      end

      it "does not authorize with expired cookie" do
        set_mini_profiler_auth_cookie(
          developer,
          issued_at:
            (ApplicationController::MINI_PROFILER_AUTH_COOKIE_EXPIRES_IN + 1.hour).ago.to_i,
        )

        get "/latest"

        expect(mini_profiler_stub).not_to have_received(:authorize_request)
      end

      it "does not authorize if user no longer exists" do
        set_mini_profiler_auth_cookie(developer)
        developer.destroy!

        get "/latest"

        expect(mini_profiler_stub).not_to have_received(:authorize_request)
      end

      it "does not authorize if user is no longer a developer" do
        set_mini_profiler_auth_cookie(developer)
        Developer.find_by(user_id: developer.id).destroy!

        get "/latest"

        expect(mini_profiler_stub).not_to have_received(:authorize_request)
      end
    end
  end
end
