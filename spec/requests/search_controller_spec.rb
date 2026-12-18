# frozen_string_literal: true

RSpec.describe SearchController do
  fab!(:awesome_topic) do
    topic = Fabricate(:topic)
    tag = Fabricate(:tag)
    topic.tags << tag
    Fabricate(:tag, target_tag_id: tag.id)
    topic
  end

  fab!(:awesome_post) do
    with_search_indexer_enabled do
      Fabricate(:post, topic: awesome_topic, raw: "this is my really awesome post")
    end
  end

  fab!(:awesome_post_2) do
    with_search_indexer_enabled { Fabricate(:post, raw: "this is my really awesome post 2") }
  end

  fab!(:user) { with_search_indexer_enabled { Fabricate(:user) } }

  fab!(:user_post) do
    with_search_indexer_enabled { Fabricate(:post, raw: "#{user.username} is a cool person") }
  end

  context "with integration" do
    before { SearchIndexer.enable }

    before do
      # TODO be a bit more strategic here instead of junking
      # all of redis
      Discourse.redis.flushdb
    end

    after { Discourse.redis.flushdb }

    context "when overloaded" do
      before { global_setting :disable_search_queue_threshold, 0.2 }

      let! :start_time do
        freeze_time
        Time.now
      end

      let! :current_time do
        freeze_time 0.3.seconds.from_now
      end

      it "errors on #query" do
        get "/search/query.json",
            headers: {
              "HTTP_X_REQUEST_START" => "t=#{start_time.to_f}",
            },
            params: {
              term: "hi there",
            }

        expect(response.status).to eq(409)
      end

      it "no results and error on #index" do
        get "/search.json",
            headers: {
              "HTTP_X_REQUEST_START" => "t=#{start_time.to_f}",
            },
            params: {
              q: "awesome",
            }

        expect(response.status).to eq(200)

        data = response.parsed_body

        expect(data["posts"]).to be_empty
        expect(data["grouped_search_result"]["error"]).not_to be_empty
      end
    end

    it "returns a 400 error if you search for null bytes" do
      term = "hello\0hello"

      get "/search/query.json", params: { term: term }

      expect(response.status).to eq(400)
    end

    it "rejects oversized search text in full-page and header searches" do
      term = (1..51).map { |number| "word#{number}" }.join(" ")

      get "/search.json", params: { q: term }
      expect(response.status).to eq(400)

      get "/search/query.json", params: { term: term }
      expect(response.status).to eq(400)
    end

    it "rejects search terms that expand past the operand limit in PostgreSQL" do
      prefixes = (0...166).map { |index| (97 + index / 26).chr + (97 + index % 26).chr }
      term = prefixes.join("\u088F")

      operands =
        (
          DB
            .query_single("SELECT numnode(to_tsquery('english', :term))", term: "'#{term}'")
            .first
            .to_i + 1
        ) / 2
      if operands <= Search::MAX_SEARCH_TERM_WORDS
        skip "PostgreSQL cluster does not split U+088F into separate lexemes"
      end

      get "/search/query.json", params: { term: term }
      expect(response.status).to eq(400)

      get "/search.json", params: { q: term }
      expect(response.status).to eq(400)
    end

    it "returns empty results when PostgreSQL rejects the text search query" do
      allow(Search).to receive(:default_ts_config).and_return("'missing_text_search_config'")

      get "/search/query.json", params: { term: "awesome", type_filter: "topic" }
      expect(response.status).to eq(200)
      expect(response.parsed_body["posts"]).to eq([])
    end

    it "matches all-tags filters by tag id without invoking to_tsquery" do
      SiteSetting.tagging_enabled = true
      SiteSetting.max_tags_per_topic = 26

      tags = (1..26).map { |index| Fabricate(:tag, name: "longtagname#{format("%08d", index)}") }
      matching_topic = Fabricate(:topic, tags: tags)
      matching_post = Fabricate(:post, topic: matching_topic, raw: "all twenty six tags")
      Fabricate(:post, topic: Fabricate(:topic, tags: tags.first(25)), raw: "missing one tag")

      queries =
        track_sql_queries do
          get "/search/query.json", params: { term: "tags:#{tags.map(&:name).join("+")}" }
        end

      expect(response.status).to eq(200)
      expect(response.parsed_body["posts"].map { |post| post["id"] }).to eq([matching_post.id])
      expect(queries.grep(/to_tsquery/i)).to be_empty
    end

    it "preserves accent-insensitive matching for positive and negative all-tags filters" do
      SiteSetting.tagging_enabled = true
      SiteSetting.search_ignore_accents = true

      accented_cafe = Fabricate(:tag, name: "café")
      plain_cafe = Fabricate(:tag, name: "cafe")
      books = Fabricate(:tag, name: "books")

      accented_books_post =
        Fabricate(:post, topic: Fabricate(:topic, tags: [accented_cafe, books]), raw: "accented")
      both_cafes_post =
        Fabricate(:post, topic: Fabricate(:topic, tags: [accented_cafe, plain_cafe]), raw: "cafes")
      books_only_post = Fabricate(:post, topic: Fabricate(:topic, tags: [books]), raw: "books only")

      get "/search/query.json", params: { term: "tags:cafe+books" }
      expect(response.status).to eq(200)
      expect(response.parsed_body["posts"].map { |post| post["id"] }).to eq(
        [accented_books_post.id],
      )

      get "/search/query.json", params: { term: "tags:books -tags:cafe+books" }
      expect(response.status).to eq(200)
      expect(response.parsed_body["posts"].map { |post| post["id"] }).to eq([books_only_post.id])

      get "/search/query.json", params: { term: "tags:café -tags:cafe+books" }
      expect(response.status).to eq(200)
      expect(response.parsed_body["posts"].map { |post| post["id"] }).to eq([both_cafes_post.id])
    end

    it "rejects oversized search terms for non-relevance sort orders before parsing tsquery" do
      SiteSetting.use_pg_headlines_for_excerpt = true
      oversized_term = "#{"a_" * 250} zebra"

      queries =
        track_sql_queries do
          get "/search/query.json", params: { term: "order:latest #{oversized_term}" }
        end

      expect(response.status).to eq(400)
      expect(queries.grep(/to_tsquery/i)).to be_empty
    end

    it "rejects over-operand terms across non-relevance orders and type filters before facet queries" do
      too_many_operands = (1..51).map { |index| "word#{index}" }.join(" ")

      queries = track_sql_queries { get "/search/query.json", params: { term: too_many_operands } }

      expect(response.status).to eq(400)
      expect(queries.grep(/FROM "users"|FROM "categories"|FROM "tags"/i)).to be_empty

      get "/search/query.json", params: { term: "order:latest #{too_many_operands}" }
      expect(response.status).to eq(400)

      get "/search/query.json", params: { term: too_many_operands, type_filter: "user" }
      expect(response.status).to eq(400)

      stop_word_padded = ((1..27).map { |index| "word#{index}" } + Array.new(27, "the")).join(" ")
      get "/search/query.json", params: { term: stop_word_padded, type_filter: "user" }
      expect(response.status).to eq(400)

      get "/search/query.json", params: { term: stop_word_padded, type_filter: "exclude_topics" }
      expect(response.status).to eq(400)

      SiteSetting.hide_user_profiles_from_public = true
      get "/search/query.json", params: { term: stop_word_padded }
      expect(response.status).to eq(200)
    end

    it "bounds excerpt plainto_tsquery operands when accented terms normalize to stopwords" do
      SiteSetting.use_pg_headlines_for_excerpt = true
      SiteSetting.search_ignore_accents = true

      at_limit = ((1..49).map { |index| "menu#{index}" } + ["thé"]).join(" ")
      over_limit = ((1..50).map { |index| "menu#{index}" } + ["thé"]).join(" ")

      get "/search.json", params: { q: at_limit }
      expect(response.status).to eq(200)

      get "/search.json", params: { q: over_limit }
      expect(response.status).to eq(400)
    end

    it "bounds excerpt plainto_tsquery operands during direct topic URL lookup" do
      SiteSetting.use_pg_headlines_for_excerpt = true
      SiteSetting.search_ignore_accents = false
      valid_url = "/t/#{awesome_post.topic.slug}/#{awesome_post.topic_id}"
      url_with_many_words =
        "#{valid_url}?#{(1..51).map { |index| "w#{index}=v#{index}" }.join("&")}"

      get "/search/query.json",
          params: {
            term: valid_url,
            type_filter: "topic",
            search_for_id: true,
          }
      expect(response.status).to eq(200)
      expect(response.parsed_body["posts"].map { |post| post["id"] }).to eq([awesome_post.id])

      get "/search/query.json",
          params: {
            term: url_with_many_words,
            type_filter: "topic",
            search_for_id: true,
          }
      expect(response.status).to eq(400)
    end

    it "can search correctly" do
      SiteSetting.use_pg_headlines_for_excerpt = true

      awesome_post_3 = Fabricate(:post, topic: Fabricate(:topic, title: "this is an awesome title"))

      get "/search/query.json", params: { term: "awesome" }

      expect(response.status).to eq(200)

      data = response.parsed_body

      expect(data["posts"].length).to eq(3)

      expect(data["posts"][0]["id"]).to eq(awesome_post_3.id)
      expect(data["posts"][0]["blurb"]).to eq(awesome_post_3.raw)
      expect(data["posts"][0]["topic_title_headline"]).to eq(
        "This is an <span class=\"#{Search::HIGHLIGHT_CSS_CLASS}\">awesome</span> title",
      )
      expect(data["topics"][0]["id"]).to eq(awesome_post_3.topic_id)

      expect(data["posts"][1]["id"]).to eq(awesome_post_2.id)
      expect(data["posts"][1]["blurb"]).to eq(
        "#{Search::GroupedSearchResults::OMISSION}this is my really <span class=\"#{Search::HIGHLIGHT_CSS_CLASS}\">awesome</span> post#{Search::GroupedSearchResults::OMISSION}",
      )
      expect(data["topics"][1]["id"]).to eq(awesome_post_2.topic_id)

      expect(data["posts"][2]["id"]).to eq(awesome_post.id)
      expect(data["posts"][2]["blurb"]).to eq(
        "this is my really <span class=\"#{Search::HIGHLIGHT_CSS_CLASS}\">awesome</span> post",
      )
      expect(data["topics"][2]["id"]).to eq(awesome_post.topic_id)
    end

    it "can search correctly with advanced search filters" do
      awesome_post.update!(raw: "#{"a" * Search::GroupedSearchResults::BLURB_LENGTH} elephant")

      get "/search/query.json", params: { term: "order:views elephant" }

      expect(response.status).to eq(200)

      data = response.parsed_body

      expect(data.dig("grouped_search_result", "term")).to eq("order:views elephant")
      expect(data["posts"].length).to eq(1)
      expect(data["posts"][0]["id"]).to eq(awesome_post.id)
      expect(data["posts"][0]["blurb"]).to include("elephant")
      expect(data["topics"][0]["id"]).to eq(awesome_post.topic_id)
    end

    it "performs the query with a type filter" do
      get "/search/query.json", params: { term: user.username, type_filter: "topic" }

      expect(response.status).to eq(200)
      data = response.parsed_body

      expect(data["posts"][0]["id"]).to eq(user_post.id)
      expect(data["users"]).to be_blank

      get "/search/query.json", params: { term: user.username, type_filter: "user" }

      expect(response.status).to eq(200)
      data = response.parsed_body

      expect(data["posts"]).to be_blank
      expect(data["users"][0]["id"]).to eq(user.id)
    end

    context "with category-restricted tags" do
      fab!(:tag_access_group, :group)
      fab!(:private_category) { Fabricate(:private_category, group: tag_access_group) }
      fab!(:category_tag) do
        Fabricate(:tag, name: "classified-category-tag", description: "Category tag description")
      end
      fab!(:category_tag_group_tag) do
        Fabricate(
          :tag,
          name: "classified-category-tag-group",
          description: "Category tag group description",
        )
      end
      fab!(:tag_group) { Fabricate(:tag_group, tags: [category_tag_group_tag]) }
      fab!(:regular_user, :user)
      fab!(:authorized_user, :user)
      fab!(:admin)

      before do
        SiteSetting.tagging_enabled = true
        CategoryTag.create!(category: private_category, tag: category_tag)
        CategoryTagGroup.create!(category: private_category, tag_group: tag_group)
        tag_access_group.add(authorized_user)
        SearchIndexer.index(category_tag, force: true)
        SearchIndexer.index(category_tag_group_tag, force: true)
      end

      it "does not expose either restriction type to anonymous users" do
        get "/search/query.json", params: { term: "classified" }

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body["tags"]).to be_empty
      end

      it "does not expose either restriction type to unauthorized regular users" do
        sign_in(regular_user)

        get "/search/query.json", params: { term: "classified" }

        expect(response).to have_http_status(:ok)
        expect(response.parsed_body["tags"]).to be_empty
      end

      it "exposes both restriction types to users who can access the category" do
        sign_in(authorized_user)

        get "/search/query.json", params: { term: "classified" }

        expect(response).to have_http_status(:ok)
        expect(
          response.parsed_body["tags"].map { |tag| tag.values_at("name", "description") },
        ).to contain_exactly(
          [category_tag.name, category_tag.description],
          [category_tag_group_tag.name, category_tag_group_tag.description],
        )
      end

      it "exposes both restriction types to admins" do
        sign_in(admin)

        get "/search/query.json", params: { term: "classified" }

        expect(response).to have_http_status(:ok)
        expect(
          response.parsed_body["tags"].map { |tag| tag.values_at("name", "description") },
        ).to contain_exactly(
          [category_tag.name, category_tag.description],
          [category_tag_group_tag.name, category_tag_group_tag.description],
        )
      end
    end

    context "when searching by topic id" do
      it "is not restricted by the minimum search-term length" do
        SiteSetting.min_search_term_length = 20_000

        get "/search/query.json",
            params: {
              term: awesome_post.topic_id,
              type_filter: "topic",
              search_for_id: true,
            }

        expect(response.status).to eq(200)
        data = response.parsed_body

        expect(data["topics"][0]["id"]).to eq(awesome_post.topic_id)
      end

      it "returns the topic matching the requested ID" do
        get "/search/query.json",
            params: {
              term: user_post.topic_id,
              type_filter: "topic",
              search_for_id: true,
            }

        expect(response.status).to eq(200)
        data = response.parsed_body

        expect(data["topics"][0]["id"]).to eq(user_post.topic_id)
      end
    end
  end

  describe "#query" do
    context "when anonymous search is disabled" do
      before { SiteSetting.allow_anonymous_search = false }

      it "requires an anonymous user to log in" do
        get "/search/query.json", params: { term: "wookie" }

        expect(response).to have_http_status(:forbidden)
        expect(response.parsed_body["error_type"]).to eq("not_logged_in")
      end

      it "allows a logged-in user" do
        sign_in(user)

        get "/search/query.json", params: { term: "wookie" }

        expect(response).to have_http_status(:ok)
      end
    end

    it "logs the search term" do
      SiteSetting.log_search_queries = true
      get "/search/query.json", params: { term: "wookie" }

      expect(response.status).to eq(200)
      expect(SearchLog.where(term: "wookie")).to be_present

      json = response.parsed_body
      search_log_id = json["grouped_search_result"]["search_log_id"]
      expect(search_log_id).to be_present

      log = SearchLog.where(id: search_log_id).first
      expect(log).to be_present
      expect(log.term).to eq("wookie")
    end

    it "returns results without logging a derived query" do
      SiteSetting.log_search_queries = true
      term = "awesome topic:#{awesome_topic.id}"

      get "/search/query.json", params: { term: term, skip_search_log: true }

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["posts"].pluck("id")).to eq([awesome_post.id])
      expect(SearchLog.where(term: term)).to be_empty
    end

    it "logs the pageview session the search was made from" do
      SiteSetting.log_search_queries = true
      session_id = SecureRandom.alphanumeric(32)

      get "/search/query.json",
          params: {
            term: "wookie",
          },
          headers: {
            "Discourse-Pageview-Session-Id" => session_id,
          }

      expect(response.status).to eq(200)
      expect(SearchLog.find_by(term: "wookie").session_id).to eq(session_id)
    end

    it "doesn't log when disabled" do
      SiteSetting.log_search_queries = false
      get "/search/query.json", params: { term: "wookie" }
      expect(response.status).to eq(200)
      expect(SearchLog.where(term: "wookie")).to be_blank
    end

    it "doesn't log when filtering by exclude_topics" do
      SiteSetting.log_search_queries = true
      get "/search/query.json", params: { term: "boop", type_filter: "exclude_topics" }
      expect(response.status).to eq(200)
      expect(SearchLog.where(term: "boop")).to be_blank
    end

    it "does not raise 500 with an empty term" do
      get "/search/query.json",
          params: {
            term: "in:first",
            type_filter: "topic",
            search_for_id: true,
          }
      expect(response.status).to eq(200)
    end

    context "when rate limited" do
      before { RateLimiter.enable }

      def unlimited_request(ip_address = "1.2.3.4")
        get "/search/query.json", params: { term: "wookie" }, env: { REMOTE_ADDR: ip_address }

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["grouped_search_result"]["error"]).to eq(nil)
      end

      def limited_request(ip_address = "1.2.3.4")
        get "/search/query.json", params: { term: "wookie" }, env: { REMOTE_ADDR: ip_address }
        expect(response.status).to eq(429)
        json = response.parsed_body
        expect(json["message"]).to eq(I18n.t("rate_limiter.slow_down"))
      end

      it "rate limits anon searches per user" do
        SiteSetting.rate_limit_search_anon_user_per_second = 2
        SiteSetting.rate_limit_search_anon_user_per_minute = 3

        start = Time.now
        freeze_time start

        unlimited_request
        unlimited_request
        limited_request

        freeze_time start + 2

        unlimited_request
        limited_request

        # cause it is a diff IP
        unlimited_request("100.0.0.0")
      end

      it "rate limits anon searches globally" do
        SiteSetting.rate_limit_search_anon_global_per_second = 2
        SiteSetting.rate_limit_search_anon_global_per_minute = 3

        t = Time.now
        freeze_time t

        unlimited_request("1.2.3.4")
        unlimited_request("1.2.3.5")
        limited_request("1.2.3.6")

        freeze_time t + 2

        unlimited_request("1.2.3.7")
        limited_request("1.2.3.8")
      end

      context "with a logged in user" do
        before { sign_in(user) }

        it "rate limits logged in searches" do
          SiteSetting.rate_limit_search_user = 3

          3.times do
            get "/search/query.json", params: { term: "wookie" }

            expect(response.status).to eq(200)
            json = response.parsed_body
            expect(json["grouped_search_result"]["error"]).to eq(nil)
          end

          get "/search/query.json", params: { term: "wookie" }
          expect(response.status).to eq(429)
          json = response.parsed_body
          expect(json["message"]).to eq(I18n.t("rate_limiter.slow_down"))
        end
      end
    end

    context "when visited by a crawler" do
      it "responds with a noindex page" do
        get "/search", params: { q: "test" }, headers: { "HTTP_USER_AGENT" => "Googlebot" }
        expect(response.status).to eq(200)
        expect(response.headers["X-Robots-Tag"]).to eq("noindex")
        expect(response.body).to include("<meta name='robots' content='noindex'>")
      end
    end
  end

  describe "#show" do
    context "when an anonymous user cannot search" do
      before { SiteSetting.allow_anonymous_search = false }

      it "redirects an HTML request to login and preserves the destination" do
        get "/search", params: { q: "猫" }

        expect(response).to redirect_to("/login")
        expect(URI.parse(response.cookies["destination_url"]).request_uri).to eq(
          "/search?q=%E7%8C%AB",
        )
      end

      it "rejects a JSON request" do
        get "/search.json", params: { q: "wookie" }

        expect(response).to have_http_status(:forbidden)
        expect(response.parsed_body["error_type"]).to eq("not_logged_in")
      end
    end

    it "doesn't raise an error when search term not specified" do
      get "/search"
      expect(response.status).to eq(200)
    end

    it "raises an error when the search term length is less than required" do
      get "/search.json", params: { q: "ba" }
      expect(response.status).to eq(400)
    end

    it "raises an error when search term is a hash" do
      get "/search.json?q[foo]"
      expect(response.status).to eq(400)
    end

    it "returns a 400 error if you search for null bytes" do
      term = "hello\0hello"

      get "/search.json", params: { q: term }
      expect(response.status).to eq(400)
    end

    it "doesn't raise an error if the page is a string number" do
      get "/search.json", params: { q: "kittens", page: "3" }
      expect(response.status).to eq(200)
    end

    it "doesn't raise an error if the page is a integer number" do
      get "/search.json", params: { q: "kittens", page: 3 }
      expect(response.status).to eq(200)
    end

    it "returns a 400 error if the page parameter is invalid" do
      get "/search.json?page=xawesome%27\"</a\&"
      expect(response.status).to eq(400)
    end

    it "returns a 400 error if the page parameter is padded with spaces" do
      get "/search.json", params: { q: "kittens", page: " 3  " }
      expect(response.status).to eq(400)
    end

    it "returns a 400 error if the page parameter is above the limit" do
      get "/search.json", params: { q: "kittens", page: 11 }
      expect(response.status).to eq(400)
    end

    it "logs the search term" do
      SiteSetting.log_search_queries = true
      get "/search.json", params: { q: "bantha" }
      expect(response.status).to eq(200)
      expect(SearchLog.where(term: "bantha")).to be_present
    end

    it "doesn't log when disabled" do
      SiteSetting.log_search_queries = false
      get "/search.json", params: { q: "bantha" }
      expect(response.status).to eq(200)
      expect(SearchLog.where(term: "bantha")).to be_blank
    end

    it "works when using a tag context" do
      tag = Fabricate(:tag, name: "awesome")
      awesome_topic.tags << tag
      SearchIndexer.index(awesome_topic, force: true)

      get "/search.json",
          params: {
            q: "awesome",
            context: "tag",
            context_id: "awesome",
            skip_context: false,
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body["posts"].length).to eq(1)
      expect(response.parsed_body["posts"][0]["id"]).to eq(awesome_post.id)
    end

    context "with restricted tags" do
      let(:restricted_tag) { Fabricate(:tag) }
      let(:admin) { Fabricate(:admin) }

      before do
        tag_group =
          Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [restricted_tag.name])
        awesome_topic.tags << restricted_tag
        SearchIndexer.index(awesome_topic, force: true)
      end

      it "works for user with tag group permission" do
        sign_in(admin)
        get "/search.json",
            params: {
              q: "awesome",
              context: "tag",
              context_id: restricted_tag.name,
              skip_context: false,
            }

        expect(response.status).to eq(200)
      end

      it "doesn’t work for user without tag group permission" do
        get "/search.json",
            params: {
              q: "awesome",
              context: "tag",
              context_id: restricted_tag.name,
              skip_context: false,
            }

        expect(response.status).to eq(403)
      end

      it "doesn’t work for tags restricted to a private category" do
        category_tag = Fabricate(:tag)
        awesome_topic.tags << category_tag
        CategoryTag.create!(
          category: Fabricate(:private_category, group: Fabricate(:group)),
          tag: category_tag,
        )

        get "/search.json",
            params: {
              q: "awesome",
              context: "tag",
              context_id: category_tag.name,
              skip_context: false,
            }

        expect(response.status).to eq(403)
      end
    end

    context "when rate limited" do
      before { RateLimiter.enable }

      def unlimited_request(ip_address = "1.2.3.4")
        get "/search.json", params: { q: "wookie" }, env: { REMOTE_ADDR: ip_address }

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["grouped_search_result"]["error"]).to eq(nil)
      end

      def limited_request(ip_address = "1.2.3.4")
        get "/search.json", params: { q: "wookie" }, env: { REMOTE_ADDR: ip_address }
        expect(response.status).to eq(429)
        json = response.parsed_body
        expect(json["message"]).to eq(I18n.t("rate_limiter.slow_down"))
      end

      it "rate limits anon searches per user" do
        SiteSetting.rate_limit_search_anon_user_per_second = 2
        SiteSetting.rate_limit_search_anon_user_per_minute = 3

        t = Time.now
        freeze_time t

        unlimited_request
        unlimited_request
        limited_request

        freeze_time(t + 2)

        unlimited_request
        limited_request
        unlimited_request("1.2.3.100")
      end

      it "rate limits anon searches globally" do
        SiteSetting.rate_limit_search_anon_global_per_second = 2
        SiteSetting.rate_limit_search_anon_global_per_minute = 3

        t = Time.now
        freeze_time t

        unlimited_request("1.1.1.1")
        unlimited_request("2.2.2.2")
        limited_request("3.3.3.3")

        freeze_time(t + 2)

        unlimited_request("4.4.4.4")
        limited_request("5.5.5.5")
      end

      context "with a logged in user" do
        before { sign_in(user) }

        it "rate limits searches" do
          SiteSetting.rate_limit_search_user = 3

          3.times do
            get "/search.json", params: { q: "bantha" }

            expect(response.status).to eq(200)
            json = response.parsed_body
            expect(json["grouped_search_result"]["error"]).to eq(nil)
          end

          get "/search.json", params: { q: "bantha" }
          expect(response.status).to eq(429)
          json = response.parsed_body
          expect(json["message"]).to eq(I18n.t("rate_limiter.slow_down"))
        end
      end
    end

    context "with lazy loaded categories" do
      fab!(:parent_category, :category)
      fab!(:category) { Fabricate(:category, parent_category: parent_category) }
      fab!(:other_category) { Fabricate(:category, parent_category: parent_category) }

      fab!(:post) do
        with_search_indexer_enabled do
          topic = Fabricate(:topic, category: category)
          Fabricate(:post, topic: topic, raw: "hello world. first topic")
        end
      end

      fab!(:other_post) do
        with_search_indexer_enabled do
          topic = Fabricate(:topic, category: other_category)
          Fabricate(:post, topic: topic, raw: "hello world. second topic")
        end
      end

      before { SiteSetting.lazy_load_categories_groups = "#{Group::AUTO_GROUPS[:anonymous_users]}" }

      it "returns extra categories and parent categories" do
        get "/search.json", params: { q: "hello" }

        categories = response.parsed_body["grouped_search_result"]["extra"]["categories"]
        expect(categories.map { |c| c["id"] }).to contain_exactly(
          parent_category.id,
          category.id,
          other_category.id,
        )
      end
    end

    describe "with content localization" do
      fab!(:localized_post) do
        post = Fabricate(:post, locale: "en", cooked: "<p>Original EN</p>")
        Fabricate(:post_localization, post: post, locale: "ja", cooked: "<p>Translated JA</p>")
        post
      end

      before do
        SiteSetting.content_localization_enabled = true
        I18n.locale = "en"
      end

      context "when show_original cookie is not set" do
        it "returns translated blurb in search results" do
          with_search_indexer_enabled { SearchIndexer.index(localized_post.topic, force: true) }

          get "/search.json", params: { q: localized_post.topic.title }

          expect(response.status).to eq(200)
          body = response.parsed_body
          expect(body["posts"]).to be_present
          cooked_or_blurb = body["posts"].first["blurb"] || body["posts"].first["cooked"]
          expect(cooked_or_blurb).to include("Translated JA").or include("Original EN")
        end
      end

      context "when automatic translation is disabled by cookie" do
        before { cookies[ContentLocalization::AUTOMATICALLY_TRANSLATE_COOKIE] = "false" }

        it "returns original blurb in search results" do
          with_search_indexer_enabled { SearchIndexer.index(localized_post.topic, force: true) }

          get "/search.json", params: { q: localized_post.topic.title }

          expect(response.status).to eq(200)
          body = response.parsed_body
          expect(body["posts"]).to be_present
          cooked_or_blurb = body["posts"].first["blurb"] || body["posts"].first["cooked"]
          expect(cooked_or_blurb).to include("Original EN")
        end
      end
    end
  end

  context "with search priority" do
    fab!(:very_low_priority_category) do
      Fabricate(:category, search_priority: Searchable::PRIORITIES[:very_low])
    end

    fab!(:low_priority_category) do
      Fabricate(:category, search_priority: Searchable::PRIORITIES[:low])
    end

    fab!(:high_priority_category) do
      Fabricate(:category, search_priority: Searchable::PRIORITIES[:high])
    end

    fab!(:very_high_priority_category) do
      Fabricate(:category, search_priority: Searchable::PRIORITIES[:very_high])
    end

    fab!(:very_low_priority_topic) { Fabricate(:topic, category: very_low_priority_category) }
    fab!(:low_priority_topic) { Fabricate(:topic, category: low_priority_category) }
    fab!(:high_priority_topic) { Fabricate(:topic, category: high_priority_category) }
    fab!(:very_high_priority_topic) { Fabricate(:topic, category: very_high_priority_category) }

    fab!(:very_low_priority_post) do
      with_search_indexer_enabled do
        Fabricate(:post, topic: very_low_priority_topic, raw: "This is a very Low Priority Post")
      end
    end

    fab!(:low_priority_post) do
      with_search_indexer_enabled do
        Fabricate(
          :post,
          topic: low_priority_topic,
          raw: "This is a Low Priority Post",
          created_at: 1.day.ago,
        )
      end
    end

    fab!(:high_priority_post) do
      with_search_indexer_enabled do
        Fabricate(:post, topic: high_priority_topic, raw: "This is a High Priority Post")
      end
    end

    fab!(:very_high_priority_post) do
      with_search_indexer_enabled do
        Fabricate(
          :post,
          topic: very_high_priority_topic,
          raw: "This is a Old but Very High Priority Post",
          created_at: 2.days.ago,
        )
      end
    end

    it "sort posts with search priority when search term is empty" do
      get "/search.json", params: { q: "status:open" }
      expect(response.status).to eq(200)
      data = response.parsed_body
      post1 = data["posts"].find { |e| e["id"] == very_high_priority_post.id }
      post2 = data["posts"].find { |e| e["id"] == very_low_priority_post.id }
      expect(data["posts"][0]["id"]).to eq(very_high_priority_post.id)
      expect(post1["id"]).to be > post2["id"]
    end

    it "sort posts with search priority when no order query" do
      SiteSetting.category_search_priority_high_weight = 999_999
      SiteSetting.category_search_priority_low_weight = 0

      get "/search.json", params: { q: "status:open Priority Post" }
      expect(response.status).to eq(200)
      data = response.parsed_body
      expect(data["posts"][0]["id"]).to eq(very_high_priority_post.id)
      expect(data["posts"][1]["id"]).to eq(high_priority_post.id)
      expect(data["posts"][2]["id"]).to eq(low_priority_post.id)
      expect(data["posts"][3]["id"]).to eq(very_low_priority_post.id)
    end

    it "doesn't sort posts with search priority when query with order" do
      get "/search.json", params: { q: "status:open order:latest Priority Post" }
      expect(response.status).to eq(200)
      data = response.parsed_body
      expect(data["posts"][0]["id"]).to eq(high_priority_post.id)
      expect(data["posts"][1]["id"]).to eq(very_low_priority_post.id)
      expect(data["posts"][2]["id"]).to eq(low_priority_post.id)
      expect(data["posts"][3]["id"]).to eq(very_high_priority_post.id)
    end
  end

  context "with search context" do
    it "returns a 400 for a string search context on full-page search" do
      get "/search.json", params: { q: "test", search_context: "user" }

      expect(response.status).to eq(400)
    end

    it "returns a 400 for a string search context on search queries" do
      get "/search/query.json", params: { term: "test", search_context: "user" }

      expect(response.status).to eq(400)
    end

    it "raises an error with an invalid context type" do
      get "/search/query.json",
          params: {
            term: "test",
            search_context: {
              type: "security",
              id: "hole",
            },
          }
      expect(response.status).to eq(400)
    end

    it "raises an error with a missing id" do
      get "/search/query.json", params: { term: "test", search_context: { type: "user" } }
      expect(response.status).to eq(400)
    end

    context "with a user" do
      it "raises an error if the user can't see the context" do
        get "/search/query.json",
            params: {
              term: "test",
              search_context: {
                type: "private_messages",
                id: user.username,
              },
            }
        expect(response).to be_forbidden
      end

      it "performs the query with a search context" do
        get "/search/query.json",
            params: {
              term: "test",
              search_context: {
                type: "user",
                id: user.username,
              },
            }

        expect(response.status).to eq(200)
      end
    end

    context "with a tag" do
      it "raises an error if the tag does not exist" do
        get "/search/query.json",
            params: {
              term: "test",
              search_context: {
                type: "tag",
                id: "important-tag",
                name: "important-tag",
              },
            }
        expect(response).to be_forbidden
      end

      it "performs the query with a search context" do
        Fabricate(:tag, name: "important-tag")
        get "/search/query.json",
            params: {
              term: "test",
              search_context: {
                type: "tag",
                id: "important-tag",
                name: "important-tag",
              },
            }

        expect(response.status).to eq(200)
      end
    end
  end

  describe "#click" do
    after { SearchLog.clear_debounce_cache! }

    it "doesn't work without the necessary parameters" do
      post "/search/click.json"
      expect(response.status).to eq(400)
    end

    it "doesn't record the click for a different user" do
      sign_in(user)

      _, search_log_id =
        SearchLog.log(
          term: SecureRandom.hex,
          search_type: :header,
          user_id: -10,
          ip_address: "127.0.0.1",
        )

      post "/search/click.json",
           params: {
             search_log_id: search_log_id,
             search_result_id: 12_345,
             search_result_type: "topic",
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to be_present
      expect(SearchLog.find(search_log_id).search_result_id).to be_blank
    end

    it "records the click for a logged in user" do
      sign_in(user)

      _, search_log_id =
        SearchLog.log(
          term: SecureRandom.hex,
          search_type: :header,
          user_id: user.id,
          ip_address: "127.0.0.1",
        )

      post "/search/click.json",
           params: {
             search_log_id: search_log_id,
             search_result_id: 12_345,
             search_result_type: "user",
           }

      expect(response.status).to eq(200)
      expect(SearchLog.find(search_log_id).search_result_id).to eq(12_345)
      expect(SearchLog.find(search_log_id).search_result_type).to eq(
        SearchLog.search_result_types[:user],
      )
    end

    it "records the click for an anonymous user" do
      get "/"
      ip_address = request.remote_ip

      _, search_log_id =
        SearchLog.log(term: SecureRandom.hex, search_type: :header, ip_address: ip_address)

      post "/search/click.json",
           params: {
             search_log_id: search_log_id,
             search_result_id: 22_222,
             search_result_type: "topic",
           }

      expect(response.status).to eq(200)
      expect(SearchLog.find(search_log_id).search_result_id).to eq(22_222)
      expect(SearchLog.find(search_log_id).search_result_type).to eq(
        SearchLog.search_result_types[:topic],
      )
    end

    it "doesn't record the click for a different IP" do
      _, search_log_id =
        SearchLog.log(term: SecureRandom.hex, search_type: :header, ip_address: "192.168.0.19")

      post "/search/click.json",
           params: {
             search_log_id: search_log_id,
             search_result_id: 22_222,
             search_result_type: "topic",
           }

      expect(response.status).to eq(200)
      expect(response.parsed_body["success"]).to be_present
      expect(SearchLog.find(search_log_id).search_result_id).to be_blank
    end

    it "records the click for search result type category" do
      get "/"
      ip_address = request.remote_ip

      _, search_log_id =
        SearchLog.log(term: SecureRandom.hex, search_type: :header, ip_address: ip_address)

      post "/search/click.json",
           params: {
             search_log_id: search_log_id,
             search_result_id: 23_456,
             search_result_type: "category",
           }

      expect(response.status).to eq(200)
      expect(SearchLog.find(search_log_id).search_result_id).to eq(23_456)
      expect(SearchLog.find(search_log_id).search_result_type).to eq(
        SearchLog.search_result_types[:category],
      )
    end

    it "records the click for search result type tag" do
      get "/"
      ip_address = request.remote_ip
      tag = Fabricate(:tag, name: "test")

      _, search_log_id =
        SearchLog.log(term: SecureRandom.hex, search_type: :header, ip_address: ip_address)

      post "/search/click.json",
           params: {
             search_log_id: search_log_id,
             search_result_id: tag.name,
             search_result_type: "tag",
           }

      expect(response.status).to eq(200)
      expect(SearchLog.find(search_log_id).search_result_id).to eq(tag.id)
      expect(SearchLog.find(search_log_id).search_result_type).to eq(
        SearchLog.search_result_types[:tag],
      )
    end
  end
end
