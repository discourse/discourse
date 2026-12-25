# coding: utf-8
# frozen_string_literal: true

RSpec.describe TopicsController do
  fab!(:topic)
  fab!(:dest_topic, :topic)
  fab!(:invisible_topic) { Fabricate(:topic, visible: false) }

  fab!(:pm, :private_message_topic)

  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:user_2) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:post_author1) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:post_author2, :user)
  fab!(:post_author3, :user)
  fab!(:post_author4, :user)
  fab!(:post_author5, :user)
  fab!(:post_author6, :user)
  fab!(:moderator)
  fab!(:admin)
  fab!(:trust_level_0)
  fab!(:trust_level_1)
  fab!(:trust_level_4)

  fab!(:category)
  fab!(:tracked_category, :category)
  fab!(:shared_drafts_category, :category)
  fab!(:staff_category) do
    Fabricate(:category).tap do |staff_category|
      staff_category.set_permissions(staff: :full)
      staff_category.save!
    end
  end

  fab!(:group_user) { Fabricate(:group_user, user:) }
  fab!(:tag)

  before { SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:everyone] }

  describe "#show" do
    fab!(:private_topic) { pm }
    fab!(:topic) { Fabricate(:post, user: post_author1).topic }

    it "serves a cached public topic after a restricted category move until its 60-second TTL expires" do
      global_setting :anon_cache_store_threshold, 1
      Middleware::AnonymousCache.enable_anon_cache
      Middleware::AnonymousCache.clear_all_cache!
      url = "#{topic.relative_url}.json"
      cooked = topic.first_post.cooked

      get url

      expect(response.status).to eq(200)
      expect(response.headers["X-Discourse-Cached"]).to eq("store")
      expect(response.parsed_body["post_stream"]["posts"].first["cooked"]).to eq(cooked)

      cache = Middleware::AnonymousCache::Helper.new(request.env)
      cache_keys = [cache.cache_key_body, cache.cache_key_other]
      cache_keys.each { |key| expect(Discourse.redis.ttl(key)).to be_between(59, 60) }

      topic.change_category_to_id(staff_category.id)

      get url

      expect(response.status).to eq(200)
      expect(response.headers["X-Discourse-Cached"]).to eq("true")
      expect(response.parsed_body["post_stream"]["posts"].first["cooked"]).to eq(cooked)

      # Redis uses its own clock, so simulate expiry after checking the real TTL.
      cache_keys.each { |key| Discourse.redis.expire(key, 0) }

      get url

      expect(response.status).to eq(404)
      expect(response.headers["X-Discourse-Cached"]).not_to eq("true")
      expect(response.parsed_body["post_stream"]).to be_nil
    ensure
      Middleware::AnonymousCache.clear_all_cache!
    end

    it "does not poison the crawler cache with the application layout" do
      global_setting :anon_cache_store_threshold, 2
      Middleware::AnonymousCache.enable_anon_cache
      Middleware::AnonymousCache.clear_all_cache!

      crawler_user_agent = "Googlebot/2.1 (+http://www.google.com/bot.html)"

      # Attacker stores application layout with crawler UA + non-HTML content type
      2.times do
        get topic.relative_url,
            headers: {
              "User-Agent" => crawler_user_agent,
              "Content-Type" => "application/json",
            }
      end

      expect(response.status).to eq(200)
      expect(response.headers["X-Discourse-Cached"]).to eq("store")
      expect(Nokogiri::HTML5.parse(response.body).at_css("body.crawler")).to be_nil

      # Real crawler request does not hit the poisoned cache
      get topic.relative_url, headers: { "User-Agent" => crawler_user_agent }

      expect(response.status).to eq(200)
      expect(response.headers["X-Discourse-Cached"]).not_to eq("true")
      expect(Nokogiri::HTML5.parse(response.body).at_css("body.crawler")).to be_present
      expect(response.body).to include(topic.first_post.cooked)
    ensure
      Middleware::AnonymousCache.clear_all_cache!
    end

    describe "when topic is not allowed" do
      it "returns a not-found response" do
        SiteSetting.detailed_404 = true
        sign_in(user)

        get "/t/#{private_topic.id}.json"

        expect(response.status).to eq(403)
        expect(response.body).to include(I18n.t("invalid_access"))
      end

      it "removes only the notifications of the refused topic" do
        refused_notification = Fabricate(:notification, user:, topic: private_topic)
        other_notifications = [
          Fabricate(:notification, user:, topic:),
          Fabricate(:notification, user:, topic: nil),
        ]
        sign_in(user)

        get "/t/#{private_topic.id}.json", params: { topic_id: topic.id }
        get "/t/#{private_topic.id}.json"

        expect(response.status).to eq(404)
        expect(Notification.exists?(refused_notification.id)).to eq(false)
        expect(Notification.where(id: other_notifications.map(&:id)).count).to eq(2)
      end
    end

    describe "when topic is allowed to a group" do
      fab!(:group) { Fabricate(:group, public_admission: true) }
      fab!(:category) { Fabricate(:private_category, group: group, user: post_author1) }
      fab!(:topic) { Fabricate(:topic, category: category, user: post_author1) }

      before { SiteSetting.detailed_404 = true }

      it "shows a descriptive error message containing the group name" do
        get "/t/#{topic.id}.json"

        extras = response.parsed_body["extras"]
        html = CGI.unescapeHTML(extras["html"])
        expect(response.status).to eq(403)
        expect(extras["title"]).to eq(I18n.t("js.errors.reasons.forbidden"))
        expect(html).to include(I18n.t("not_in_group.title_topic", group: group.name))
        expect(html).to include(I18n.t("not_in_group.join_group"))

        get "/t/#{topic.id}"
        expect(response).to have_http_status(:forbidden)
        expect(css_select("title").text).to include(I18n.t("js.errors.reasons.forbidden"))
      end
    end

    it "correctly renders canonicals" do
      get "/t/#{topic.id}", params: { slug: topic.slug }

      expect(response.status).to eq(200)
      expect(css_select("link[rel=canonical]").length).to eq(1)
      expect(response.headers["Cache-Control"]).to eq("no-cache, no-store")
    end

    it "returns 301 even if slug does not match URL" do
      # in the past we had special logic for unlisted topics
      # we would require slug unless you made a json call
      # this was not really providing any security
      #
      # we no longer require a topic be visible to perform url correction
      # if you need to properly hide a topic for users use a secure category
      # or a PM
      Fabricate(:post, user: post_author1, topic: invisible_topic)

      get "/t/#{invisible_topic.id}.json", params: { slug: invisible_topic.slug }
      expect(response.status).to eq(200)

      get "/t/#{topic.id}.json", params: { slug: "just-guessing" }
      expect(response.status).to eq(301)

      get "/t/#{topic.slug}.json"
      expect(response.status).to eq(301)
    end

    it "returns the public topic without recording a view or an incoming link" do
      expect do get "/t/#{topic.slug}/#{topic.id}.json" end.not_to change {
        [TopicViewItem.count, IncomingLink.count]
      }

      expect(response.status).to eq(200)
      expect(response.headers["X-Robots-Tag"]).to be_nil
      expect(response.headers["Discourse-Readonly"]).to be_nil
    end

    it "does not expose private message tag descriptions when the viewer cannot see tags" do
      SiteSetting.tagging_enabled = true
      SiteSetting.pm_tags_allowed_for_groups = Group::AUTO_GROUPS[:admins].to_s
      pm_post = Fabricate(:private_message_post, user: admin, recipient: user)
      pm_topic = pm_post.topic
      pm_tag = Fabricate(:tag, name: "secret-pm-tag", description: "secret PM tag description")
      pm_topic.tags << pm_tag

      sign_in(user)
      get "/t/#{pm_topic.slug}/#{pm_topic.id}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body).not_to have_key("tags")
      expect(response.parsed_body).not_to have_key("tags_descriptions")
    end

    it "does not expose tags restricted to inaccessible categories" do
      SiteSetting.tagging_enabled = true
      public_tag = Fabricate(:tag, name: "public-tag", description: "public tag description")
      restricted_tag =
        Fabricate(:tag, name: "restricted-tag", description: "restricted tag description")
      topic.tags = [public_tag, restricted_tag]
      private_category = Fabricate(:private_category, group: Group[:staff])
      private_category.tags = [restricted_tag]

      get "/t/#{topic.slug}/#{topic.id}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["tags"].map { |tag| tag["name"] }).to contain_exactly(
        public_tag.name,
      )
      expect(response.parsed_body["tags_descriptions"]).to eq(
        { public_tag.name => public_tag.description },
      )

      sign_in(admin)
      get "/t/#{topic.slug}/#{topic.id}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["tags"].map { |tag| tag["name"] }).to contain_exactly(
        public_tag.name,
        restricted_tag.name,
      )
      expect(response.parsed_body["tags_descriptions"]).to eq(
        public_tag.name => public_tag.description,
        restricted_tag.name => restricted_tag.description,
      )
    end

    it "does not expose links from hidden posts in topic details to non-staff viewers" do
      test_topic = Fabricate(:topic, user: post_author1)
      visible_post = Fabricate(:post, topic: test_topic, user: post_author1)
      hidden_post = Fabricate(:post, topic: test_topic, user: post_author1)

      Fabricate(
        :topic_link,
        post: visible_post,
        url: "https://visible-link.example.com",
        domain: "visible-link.example.com",
        clicks: 1,
        title: "Visible title",
      )
      Fabricate(
        :topic_link,
        post: hidden_post,
        url: "https://hidden-link.example.com",
        domain: "hidden-link.example.com",
        clicks: 1,
        title: "Hidden title",
      )

      hidden_post.hide!(PostActionType.types[:off_topic])

      get "/t/#{test_topic.slug}/#{test_topic.id}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["details"]["links"]).to contain_exactly(
        a_hash_including("url" => "https://visible-link.example.com", "title" => "Visible title"),
      )

      sign_in(moderator)
      get "/t/#{test_topic.slug}/#{test_topic.id}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["details"]["links"]).to contain_exactly(
        a_hash_including("url" => "https://visible-link.example.com", "title" => "Visible title"),
        a_hash_including("url" => "https://hidden-link.example.com", "title" => "Hidden title"),
      )
    end

    it "does not expose links from unlisted topics to anonymous viewers" do
      public_post = Fabricate(:post, user: post_author1)
      public_topic = public_post.topic
      public_source_topic = Fabricate(:topic, user: post_author1, title: "Public source topic")
      public_source_post =
        Fabricate(
          :post,
          topic: public_source_topic,
          user: post_author1,
          raw:
            "#{Discourse.base_url_no_prefix}#{public_topic.relative_url(public_post.post_number)}",
        )
      unlisted_source_topic = Fabricate(:topic, user: post_author1, title: "Unlisted source topic")
      unlisted_source_post =
        Fabricate(
          :post,
          topic: unlisted_source_topic,
          user: post_author1,
          raw:
            "#{Discourse.base_url_no_prefix}#{public_topic.relative_url(public_post.post_number)}",
        )

      TopicLink.extract_from(public_source_post)
      TopicLink.extract_from(unlisted_source_post)
      unlisted_source_topic.update_column(:visible, false)

      get "/t/#{public_topic.slug}/#{public_topic.id}.json"

      expect(response).to have_http_status(:ok)
      serialized_public_post =
        response
          .parsed_body
          .dig("post_stream", "posts")
          .find { |post| post["id"] == public_post.id }
      expect(serialized_public_post["link_counts"]).to contain_exactly(
        a_hash_including(
          "url" =>
            "#{Discourse.base_url_no_prefix}#{public_source_topic.relative_url(public_source_post.post_number)}",
          "title" => public_source_topic.title,
        ),
      )
    end

    it "does not expose linkbacks from hidden or whisper source posts to non-staff viewers" do
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s

      public_post = Fabricate(:post, user: post_author1)
      public_topic = public_post.topic
      link_url =
        "#{Discourse.base_url_no_prefix}#{public_topic.relative_url(public_post.post_number)}"

      visible_source_topic = Fabricate(:topic, user: post_author1, title: "Visible source topic")
      Fabricate(:post, topic: visible_source_topic, user: post_author1, raw: "op body")
      visible_source_post =
        Fabricate(:post, topic: visible_source_topic, user: post_author1, raw: link_url)

      hidden_source_topic = Fabricate(:topic, user: post_author1, title: "Hidden source topic")
      Fabricate(:post, topic: hidden_source_topic, user: post_author1, raw: "op body")
      hidden_source_post =
        Fabricate(:post, topic: hidden_source_topic, user: post_author1, raw: link_url)

      whisper_source_topic = Fabricate(:topic, user: post_author1, title: "Whisper source topic")
      Fabricate(:post, topic: whisper_source_topic, user: post_author1, raw: "op body")
      whisper_source_post =
        Fabricate(:post, topic: whisper_source_topic, user: post_author1, raw: link_url)

      TopicLink.extract_from(visible_source_post)
      TopicLink.extract_from(hidden_source_post)
      TopicLink.extract_from(whisper_source_post)

      hidden_source_post.hide!(PostActionType.types[:off_topic])
      whisper_source_post.update!(post_type: Post.types[:whisper])

      get "/t/#{public_topic.slug}/#{public_topic.id}.json"

      expect(response).to have_http_status(:ok)
      serialized_public_post =
        response.parsed_body.dig("post_stream", "posts").find { |p| p["id"] == public_post.id }
      expect(serialized_public_post["link_counts"].map { |l| l["title"] }).to contain_exactly(
        "Visible source topic",
      )

      sign_in(moderator)
      get "/t/#{public_topic.slug}/#{public_topic.id}.json"

      expect(response).to have_http_status(:ok)
      serialized_public_post =
        response.parsed_body.dig("post_stream", "posts").find { |p| p["id"] == public_post.id }
      expect(serialized_public_post["link_counts"].map { |l| l["title"] }).to contain_exactly(
        "Visible source topic",
        "Hidden source topic",
        "Whisper source topic",
      )
    end

    it "does not expose hidden post link counts", :aggregate_failures do
      first_post = Fabricate(:post, user: post_author1)
      test_topic = first_post.topic
      visible_post = Fabricate(:post, topic: test_topic, user: post_author1)
      hidden_post =
        Fabricate(
          :post,
          topic: test_topic,
          user: post_author1,
          hidden: true,
          hidden_reason_id: Post.hidden_reasons[:flag_threshold_reached],
        )

      visible_link =
        Fabricate(
          :topic_link,
          post: visible_post,
          url: "https://visible-link-count.example.com",
          domain: "visible-link-count.example.com",
          title: "Visible link count title",
        )
      hidden_link =
        Fabricate(
          :topic_link,
          post: hidden_post,
          url: "https://hidden-link-count.example.com",
          domain: "hidden-link-count.example.com",
          title: "Hidden link count title",
        )

      sign_in(user_2)

      get "/t/#{test_topic.slug}/#{test_topic.id}.json"

      expect(response.status).to eq(200)
      show_posts = response.parsed_body.dig("post_stream", "posts")
      show_hidden_post = show_posts.find { |post| post["id"] == hidden_post.id }
      show_visible_post = show_posts.find { |post| post["id"] == visible_post.id }
      expect(show_hidden_post).to include("hidden" => true, "can_see_hidden_post" => false)
      expect(show_hidden_post).not_to have_key("link_counts")
      expect(show_visible_post["link_counts"]).to contain_exactly(
        a_hash_including("url" => visible_link.url, "title" => visible_link.title),
      )
      expect(response.body).not_to include(hidden_link.url)

      get "/t/#{test_topic.id}/posts.json", params: { post_ids: [hidden_post.id, visible_post.id] }

      expect(response.status).to eq(200)
      posts = response.parsed_body.dig("post_stream", "posts")
      posts_hidden_post = posts.find { |post| post["id"] == hidden_post.id }
      posts_visible_post = posts.find { |post| post["id"] == visible_post.id }
      expect(posts_hidden_post).to include("hidden" => true, "can_see_hidden_post" => false)
      expect(posts_hidden_post).not_to have_key("link_counts")
      expect(posts_visible_post["link_counts"]).to contain_exactly(
        a_hash_including("url" => visible_link.url, "title" => visible_link.title),
      )
      expect(response.body).not_to include(hidden_link.url)
    end

    it "keeps the preview params when redirecting a short topic URL" do
      get "/t/#{topic.id}",
          params: {
            preview_theme_id: 9999,
            preview_base_font: "lora",
            preview_heading_font: "roboto",
            preview_component_ids: "12,13",
          }

      expect(response.status).to eq(301)
      expect(response).to redirect_to(
        "#{topic.relative_url}?preview_theme_id=9999&preview_base_font=lora&preview_heading_font=roboto&preview_component_ids=12%2C13",
      )
    end

    it "shows a blank-slug topic without redirecting" do
      topic.update_columns(title: "", slug: nil)
      topic.reload

      get "/t/#{topic.id}"

      expect(response.status).to eq(200)
    end

    context "with paginated posts" do
      fab!(:paginated_topic) { Fabricate(:topic, user: post_author1) }
      fab!(:posts) { Fabricate.times(2, :post, topic: paginated_topic, user: post_author1) }

      before { TopicView.stubs(:chunk_size).returns(2) }

      it "redirects over-range pages to the last page, preserving the locale" do
        Fabricate(:post, topic: paginated_topic, user: post_author1)
        Topic.reset_highest(paginated_topic.id)

        get paginated_topic.relative_url, params: { page: 5 }
        expect(response).to redirect_to("#{paginated_topic.relative_url}?page=2")

        get paginated_topic.relative_url, params: { :page => 5, Discourse::LOCALE_PARAM => "ja" }
        expect(response).to redirect_to(
          "#{paginated_topic.relative_url}?page=2&#{Discourse::LOCALE_PARAM}=ja",
        )
      end

      it "omits page one from redirects, preserving the locale" do
        get "#{topic.relative_url}.json", params: { page: 2 }
        expect(response).to redirect_to("#{topic.relative_url}.json")

        get topic.relative_url, params: { :page => 2, Discourse::LOCALE_PARAM => "ja" }
        expect(response).to redirect_to("#{topic.relative_url}?#{Discourse::LOCALE_PARAM}=ja")
      end

      it "uses the viewer-visible post count to find the last page" do
        SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
        Fabricate(:post, topic: paginated_topic, user: moderator, post_type: Post.types[:whisper])
        Topic.reset_highest(paginated_topic.id)

        get "#{paginated_topic.relative_url}.json", params: { page: 2 }
        expect(response).to redirect_to("#{paginated_topic.relative_url}.json")

        sign_in(admin)
        get "#{paginated_topic.relative_url}.json", params: { page: 2 }
        expect(response.status).to eq(200)
      end
    end

    it "redirects slug-only URLs, retaining only valid navigation parameters" do
      get "/t/#{topic.slug}"
      expect(response).to redirect_to(topic.relative_url)

      get "/t/#{topic.slug}", params: { post_number: 42 }
      expect(response).to redirect_to("#{topic.relative_url}/42")

      get "/t/#{topic.slug}", params: { post_number: 42, page: 123 }
      expect(response).to redirect_to("#{topic.relative_url}/42?page=123")

      get "/t/#{topic.slug}", params: { post_number: 42, page: [2] }
      expect(response).to redirect_to("#{topic.relative_url}/42?page=1")

      get "/t/#{topic.slug}", params: { silly_param: "hehe" }
      expect(response).to redirect_to(topic.relative_url)
    end

    it "resolves numeric-looking slugs before looking up a topic ID" do
      topic.update_column(:slug, "#{dest_topic.id}-reasons-discourse-is-awesome")

      get "/t/#{dest_topic.id}-reasons-discourse-is-awesome"

      expect(response).to redirect_to(topic.relative_url)
    end

    it "rejects arrays and nested objects as topic IDs" do
      get "/t/#{topic.id}/summary?id[]=a,b"
      expect(response.status).to eq(400)

      get "/t/#{topic.id}/summary?id[foo]=a"
      expect(response.status).to eq(400)
    end

    context "when nested replies are the default" do
      before do
        SiteSetting.nested_replies_enabled = true
        SiteSetting.nested_replies_default = true
      end

      it "keeps regular and embedded topics on the topic route" do
        get topic.relative_url
        expect(response.status).to eq(200)

        get topic.relative_url, params: { embed_mode: "true" }
        expect(response.status).to eq(200)

        get topic.relative_url, params: { embed_mode: "true", class_name: "lee-af" }
        expect(response.status).to eq(200)
      end

      it "keeps crawlers on the crawler layout" do
        get topic.relative_url, headers: { "HTTP_USER_AGENT" => "Googlebot" }

        expect(response.status).to eq(200)
        expect(response.body).to have_tag(:body, with: { class: "crawler" })
      end

      it "keeps private messages on the topic route" do
        Fabricate(:post, topic: pm, user: pm.user)
        sign_in(pm.user)

        get pm.relative_url

        expect(response.status).to eq(200)
        expect(response).not_to redirect_to("/n/#{pm.slug}/#{pm.id}")
        expect(response.body).to have_tag("script#data-preloaded") do |element|
          preloaded = JSON.parse(element.current_scope.text)
          expect(preloaded).to have_key("topic_#{pm.id}")
          expect(preloaded).not_to have_key("nested_topic_#{pm.id}")
        end
      end

      it "returns flat topic JSON for private messages even when nested_view=true" do
        Fabricate(:post, topic: pm, user: pm.user)
        sign_in(pm.user)

        get "/t/#{pm.id}.json", params: { nested_view: true }

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["post_stream"]).to be_present
        expect(json).not_to have_key("roots")
      end
    end

    context "with nested replies single-request responses and preloading" do
      fab!(:nested_topic) { Fabricate(:topic, user: user) }
      fab!(:op) do
        Fabricate(:post, topic: nested_topic, user: user, post_number: 1, raw: "Original OP body")
      end
      fab!(:root_reply) do
        Fabricate(:post, topic: nested_topic, user: user, raw: "First root reply")
      end
      fab!(:child_reply) do
        Fabricate(
          :post,
          topic: nested_topic,
          user: user,
          raw: "Nested child reply",
          reply_to_post_number: root_reply.post_number,
        )
      end
      fab!(:flat_topic) { Fabricate(:topic, user: user) }
      fab!(:flat_op) { Fabricate(:post, topic: flat_topic, user: user, post_number: 1) }

      before do
        SiteSetting.nested_replies_enabled = true
        Fabricate(:nested_topic, topic: nested_topic)
      end

      it "keeps /t/:id.json backwards-compatible when nested_view param is absent" do
        get "/t/#{nested_topic.id}.json"

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["is_nested_view"]).to eq(true)
        expect(json["post_stream"]).to be_present
        expect(json).not_to have_key("roots")
      end

      it "returns the nested root payload in a single request when nested_view=true" do
        get "/t/#{nested_topic.id}.json", params: { nested_view: true, sort: "old" }

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json).not_to have_key("post_stream")
        expect(json.dig("topic", "id")).to eq(nested_topic.id)
        expect(json.dig("op_post", "post_number")).to eq(1)
        expect(json["roots"].map { |r| r["post_number"] }).to eq([root_reply.post_number])
        expect(json["sort"]).to eq("old")
      end

      it "returns the nested context payload for /t/:id/:post_number.json when nested_view=true" do
        get "/t/#{nested_topic.id}/#{child_reply.post_number}.json",
            params: {
              nested_view: true,
              sort: "new",
              context: 0,
            }

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json).not_to have_key("post_stream")
        expect(json.dig("target_post", "post_number")).to eq(child_reply.post_number)
        expect(json["ancestor_chain"]).to eq([])
        expect(json["effective_sort"]).to eq("new")
      end

      it "returns roots when /t/:id/1.json is requested with nested_view=true" do
        get "/t/#{nested_topic.id}/1.json", params: { nested_view: true }

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["roots"]).to be_present
        expect(json).not_to have_key("target_post")
      end

      it "returns flat topic JSON for non-nested topics even when nested_view=true" do
        get "/t/#{flat_topic.id}.json", params: { nested_view: true }

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["post_stream"]).to be_present
        expect(json).not_to have_key("roots")
      end

      it "marks the nested topic caught up on tracked nested_view=true JSON requests" do
        reader = Fabricate(:user)
        sign_in(reader)

        get "/t/#{nested_topic.id}.json", params: { nested_view: true, track_visit: true }

        expect(response.status).to eq(200)
        Scheduler::Defer.do_all_work

        topic_user = TopicUser.find_by(user: reader, topic: nested_topic)
        expect(topic_user.last_read_post_number).to eq(child_reply.post_number)
      end

      it "preserves TopicsController error handling for missing and restricted topics with nested_view=true" do
        get "/t/999999.json", params: { nested_view: true }

        expect(response.status).to eq(404)
        expect(response.parsed_body.dig("extras", "html")).to be_present

        group = Fabricate(:group, public_admission: true)
        private_category = Fabricate(:private_category, group: group)
        private_topic = Fabricate(:topic, category: private_category)
        Fabricate(:post, topic: private_topic, post_number: 1)
        Fabricate(:nested_topic, topic: private_topic)
        SiteSetting.detailed_404 = true
        sign_in(Fabricate(:user))

        get "/t/#{private_topic.id}.json", params: { nested_view: true }

        expect(response.status).to eq(403)
        expect(CGI.unescapeHTML(response.parsed_body.dig("extras", "html"))).to include(
          I18n.t("not_in_group.title_topic", group: group.name),
        )
      end

      it "preloads nested_topic_ instead of flat topic_ on HTML application loads and keeps meta tags" do
        reader = Fabricate(:user)
        sign_in(reader)

        get nested_topic.relative_url

        expect(response.status).to eq(200)
        expect(response.body).to include("Original OP body")
        expect(response.body).to have_tag("script#data-preloaded") do |element|
          preloaded = JSON.parse(element.current_scope.text)
          expect(preloaded).not_to have_key("topic_#{nested_topic.id}")
          nested_data = JSON.parse(preloaded["nested_topic_#{nested_topic.id}"])
          expect(nested_data.dig("topic", "id")).to eq(nested_topic.id)
          expect(nested_data["roots"].map { |r| r["post_number"] }).to eq([root_reply.post_number])
        end

        Scheduler::Defer.do_all_work

        topic_user = TopicUser.find_by(user: reader, topic: nested_topic)
        expect(topic_user.last_read_post_number).to eq(child_reply.post_number)
      end

      it "preloads nested context on HTML loads targeting a specific reply" do
        sign_in(Fabricate(:user))
        get "#{nested_topic.relative_url}/#{child_reply.post_number}",
            params: {
              context: 0,
              u: user.username,
            }

        expect(response.status).to eq(200)
        expect(response.body).to have_tag("script#data-preloaded") do |element|
          preloaded = JSON.parse(element.current_scope.text)
          expect(preloaded).not_to have_key("topic_#{nested_topic.id}")
          nested_data = JSON.parse(preloaded["nested_topic_#{nested_topic.id}"])
          expect(nested_data.dig("target_post", "post_number")).to eq(child_reply.post_number)
          expect(nested_data["ancestor_chain"]).to eq([])
        end
        Scheduler::Defer.do_all_work
        expect(IncomingLink.where(user: user, post: child_reply)).to exist
      end

      it "limits nested HTML metadata to posts visible to the reader" do
        sign_in(Fabricate(:user))
        child_reply.trash!

        get "#{nested_topic.relative_url}/#{child_reply.post_number}"

        expect(response.status).to eq(200)
        expect(response.body).not_to include(child_reply.raw)
      end

      it "preloads flat topic_ for non-nested topics on HTML loads" do
        get flat_topic.relative_url

        expect(response.status).to eq(200)
        expect(response.body).to have_tag("script#data-preloaded") do |element|
          preloaded = JSON.parse(element.current_scope.text)
          expect(preloaded).to have_key("topic_#{flat_topic.id}")
          expect(preloaded).not_to have_key("nested_topic_#{flat_topic.id}")
        end
      end

      it "handles post-less nested topics without error" do
        empty_nested = Fabricate(:topic, user: user)
        Fabricate(:nested_topic, topic: empty_nested)

        get "/t/#{empty_nested.id}.json", params: { nested_view: true }

        expect(response.status).to eq(200)
        json = response.parsed_body
        expect(json["op_post"]).to be_nil
        expect(json["roots"]).to eq([])
      end
    end

    it "returns not found for unknown slugs, missing IDs, and IDs beyond database limits" do
      %w[
        /t/nope-nope.json
        /t/made-up-topic-slug/123456.json
        /t/made-up-topic-slug/5014217323220164041.json
      ].each do |path|
        get path
        expect(response.status).to eq(404), path
      end
    end

    it "doesn't use print mode when print equals false" do
      SiteSetting.max_prints_per_hour_per_user = 0

      get "/t/#{topic.slug}/#{topic.id}.json?print=false"
      expect(response.status).to eq(200)
    end

    it "does not result in N+1 queries problem when multiple topic participants have primary or flair group configured" do
      Group.user_trust_level_change!(post_author1.id, post_author1.trust_level)
      user2 = post_author2
      user3 = post_author3
      Fabricate(:post, topic: topic, user: user2)
      Fabricate(:post, topic: topic, user: user3)
      group = Fabricate(:group)
      user2.update!(primary_group: group)
      user3.update!(flair_group: group)

      # warm up
      get "/t/#{topic.id}.json"
      expect(response.status).to eq(200)

      first_request_queries =
        track_sql_queries do
          get "/t/#{topic.id}.json"

          expect(response.status).to eq(200)

          expect(
            response.parsed_body["details"]["participants"].map { |u| u["id"] },
          ).to contain_exactly(post_author1.id, user2.id, user3.id)
        end

      group2 = Fabricate(:group)
      user4 = post_author4
      user5 = post_author5
      user4.update!(flair_group: group2)
      user5.update!(primary_group: group2)
      Fabricate(:post, topic: topic, user: user4)
      Fabricate(:post, topic: topic, user: user5)

      second_request_queries =
        track_sql_queries do
          get "/t/#{topic.id}.json"

          expect(response.status).to eq(200)

          expect(
            response.parsed_body["details"]["participants"].map { |u| u["id"] },
          ).to contain_exactly(post_author1.id, user2.id, user3.id, user4.id, user5.id)
        end

      expect(second_request_queries.count).to eq(first_request_queries.count)
    end

    it "does not result in N+1 queries loading mentioned users" do
      SiteSetting.enable_user_status = true

      post =
        Fabricate(
          :post,
          raw:
            "post with many mentions: @#{user.username}, @#{user_2.username}, @#{admin.username}, @#{moderator.username}",
        )

      queries = track_sql_queries { get "/t/#{post.topic_id}.json" }

      user_statuses_queries = queries.filter { |q| q =~ /FROM "?user_statuses"?/ }
      expect(user_statuses_queries.size).to eq(2) # for current user and for all mentioned users

      user_options_queries = queries.filter { |q| q =~ /FROM "?user_options"?/ }
      expect(user_options_queries.size).to eq(1) # for all mentioned users
    end

    context "when content_localization_enabled true" do
      before do
        SiteSetting.content_localization_enabled = true
        SiteSetting.content_localization_allowed_groups = Group::AUTO_GROUPS[:everyone]
      end

      it "does not result in N+1 queries when loading a localized post" do
        3.times do
          Fabricate(
            :post_localization,
            post: Fabricate(:post, topic: topic, user: post_author1, locale: "ja"),
            locale: "en",
          )
        end

        queries =
          track_sql_queries do
            sign_in(admin)
            get "/t/#{topic.slug}/#{topic.id}.json"
          end

        queries = queries.filter { |q| q =~ /FROM "?post_localizations"?/ }
        expect(queries.size).to eq(1)
      end

      context "with an internal topic onebox" do
        fab!(:reader) { Fabricate(:user, locale: "ja") }
        fab!(:onebox_topic) do
          Fabricate(:topic, user: post_author1, title: "Sun Tzu's strategies", locale: "en")
        end
        fab!(:onebox_post) do
          Fabricate(
            :post,
            topic: onebox_topic,
            user: post_author1,
            post_number: 1,
            locale: "en",
            raw: "Subdue them.",
          )
        end
        fab!(:host_topic) { Fabricate(:topic, user: post_author1, locale: "ja") }
        fab!(:host_post) do
          Fabricate(
            :post,
            topic: host_topic,
            user: post_author1,
            post_number: 1,
            locale: "ja",
            raw: "見てください",
          )
        end

        fab!(:onebox_topic_localization) do
          Fabricate(:topic_localization, topic: onebox_topic, locale: "ja", title: "孫子の兵法")
        end
        fab!(:onebox_post_localization) do
          Fabricate(:post_localization, post: onebox_post, locale: "ja", cooked: "<p>戦わずして勝つ</p>")
        end
        fab!(:onebox_link) do
          TopicLink.create!(
            topic: host_topic,
            post: host_post,
            user: host_post.user,
            url: onebox_post.url,
            domain: Discourse.current_hostname,
            internal: true,
            quote: true,
            reflection: false,
            link_topic_id: onebox_topic.id,
            link_post_id: onebox_post.id,
          )
        end

        before do
          SiteSetting.allowed_user_locales = "all"
          SiteSetting.content_localization_supported_locales = "en|ja"
        end

        def host_post_json
          get "/t/#{host_topic.id}.json"
          expect(response.status).to eq(200)
          response.parsed_body["post_stream"]["posts"].find { |p| p["id"] == host_post.id }
        end

        it "returns localized onebox data for a reader in their own language" do
          sign_in(reader)

          entry = host_post_json["localized_oneboxes"].first
          expect(entry["title"]).to eq("孫子の兵法")
          expect(entry["excerpt"]).to include("戦わずして勝つ")
        end

        it "omits localized onebox data when the reader disables automatic translation" do
          reader.user_option.update!(automatically_translate: false)
          sign_in(reader)

          expect(host_post_json.key?("localized_oneboxes")).to eq(false)
        end
      end
    end

    context "with serialize_post_user_badges" do
      fab!(:badge)
      before do
        theme = Fabricate(:theme)
        theme.theme_modifier_set.update!(serialize_post_user_badges: [badge.name])
        SiteSetting.default_theme_id = theme.id
      end

      it "correctly returns user badges that are registered" do
        first_post = topic.posts.order(:post_number).first
        first_post.user.user_badges.create!(
          badge_id: badge.id,
          granted_at: Time.zone.now,
          granted_by: Discourse.system_user,
        )

        expected_payload = {
          "users" => {
            first_post.user_id.to_s => {
              "id" => first_post.user.id,
              "badge_ids" => [badge.id],
            },
          },
          "badges" => {
            badge.id.to_s => {
              "id" => badge.id,
              "name" => badge.name,
              "slug" => badge.slug,
              "description" => badge.description,
              "icon" => badge.icon,
              "image_url" => badge.image_url,
              "badge_grouping_id" => badge.badge_grouping_id,
              "badge_type_id" => badge.badge_type_id,
            },
          },
        }

        get "/t/#{topic.slug}/#{topic.id}.json"
        user_badges = response.parsed_body["user_badges"]
        expect(user_badges).to eq(expected_payload)

        get "/t/#{topic.id}/posts.json?post_ids[]=#{first_post.id}"
        user_badges = response.parsed_body["user_badges"]
        expect(user_badges).to eq(expected_payload)
      end
    end

    it "keeps the locale param when redirecting to the correct slug" do
      get "/t/#{topic.slug}", params: { Discourse::LOCALE_PARAM => "ja" }

      expect(response).to redirect_to("#{topic.relative_url}?#{Discourse::LOCALE_PARAM}=ja")

      get "/t/wrong-slug/#{topic.id}", params: { Discourse::LOCALE_PARAM => "ja" }

      expect(response).to redirect_to("#{topic.relative_url}?#{Discourse::LOCALE_PARAM}=ja")
    end

    it "omits page zero when redirecting to the correct slug" do
      get "/t/wrong-slug/#{topic.id}", params: { page: 0 }

      expect(response).to redirect_to(topic.relative_url)
    end

    it "encodes the locale param when redirecting to the correct slug" do
      locale = "en，但他们的解决方案"

      get "/t/wrong-slug/#{topic.id}", params: { Discourse::LOCALE_PARAM => locale }

      expect(response).to have_http_status(:moved_permanently)
      expect(response.location).to eq(
        "#{Discourse.base_url}#{topic.relative_url}?#{Discourse::LOCALE_PARAM}=en%EF%BC%8C%E4%BD%86%E4%BB%96%E4%BB%AC%E7%9A%84%E8%A7%A3%E5%86%B3%E6%96%B9%E6%A1%88",
      )
    end

    context "with registered redirect_to_correct_topic_additional_query_parameters" do
      let(:modifier_block) { Proc.new { |allowed_params| allowed_params << :silly_param } }

      it "retains the permitted query param when redirecting" do
        plugin_instance = Plugin::Instance.new
        plugin_instance.register_modifier(
          :redirect_to_correct_topic_additional_query_parameters,
          &modifier_block
        )

        get "/t/#{topic.slug}", params: { silly_param: "hehe" }

        expect(response).to redirect_to("#{topic.relative_url}?silly_param=hehe")
      ensure
        DiscoursePluginRegistry.unregister_modifier(
          plugin_instance,
          :redirect_to_correct_topic_additional_query_parameters,
          &modifier_block
        )
      end
    end

    context "when a topic with nil slug exists" do
      before { dest_topic.update_column(:slug, nil) }

      it "returns a 404 when slug and topic id do not match a topic" do
        get "/t/made-up-topic-slug/123123.json"
        expect(response.status).to eq(404)
      end
    end

    context "with permission errors" do
      fab!(:allowed_user, :user)
      fab!(:allowed_group, :group)
      fab!(:accessible_group) { Fabricate(:group, public_admission: true) }
      fab!(:secure_category) { Fabricate(:private_category, group: allowed_group) }
      fab!(:allowed_membership) { Fabricate(:group_user, group: allowed_group, user: allowed_user) }
      fab!(:accessible_category) { Fabricate(:private_category, group: accessible_group) }
      fab!(:normal_topic) { Fabricate(:topic, user: post_author1) }
      fab!(:secure_topic) { Fabricate(:topic, user: post_author1, category: secure_category) }
      fab!(:private_topic) do
        Fabricate(:private_message_topic, user: allowed_user, recipient: post_author2)
      end

      fab!(:deleted_topic_id) { Fabricate(:deleted_topic, user: post_author1).id }
      fab!(:deleted_secure_topic_id) do
        Fabricate(:topic, user: post_author1, category: secure_category, deleted_at: 1.day.ago).id
      end
      fab!(:deleted_private_topic_id) do
        Fabricate(
          :private_message_topic,
          user: allowed_user,
          recipient: post_author2,
          deleted_at: 1.day.ago,
        ).id
      end

      let(:deleted_topic) { Topic.with_deleted.find(deleted_topic_id) }
      let(:deleted_secure_topic) { Topic.with_deleted.find(deleted_secure_topic_id) }
      let(:deleted_private_topic) { Topic.with_deleted.find(deleted_private_topic_id) }

      let!(:nonexistent_topic_id) { Topic.last.id + 10_000 }

      fab!(:secure_accessible_topic) do
        Fabricate(:topic, user: post_author1, category: accessible_category)
      end

      shared_examples "topic access responses" do |expected, request_json:|
        it "returns the expected access response for each topic URL" do
          format = request_json ? ".json" : ""

          actual =
            expected.to_h do |name, _status|
              path =
                if name == :nonexistent
                  "/t/garbage-slug/#{nonexistent_topic_id}#{format}"
                else
                  requested_topic = public_send(name)
                  "/t/#{requested_topic.slug}/#{requested_topic.id}#{format}"
                end

              get path
              [name, response.status]
            end

          expect(actual).to eq(expected)

          get "/t/#{secure_topic.slug}#{format}"
          expect(response.status).to eq(
            expected[:secure_topic] == 200 ? 301 : expected[:secure_topic],
          )
        end
      end

      context "without detailed error pages" do
        before { SiteSetting.detailed_404 = false }

        context "when anonymous" do
          expected = {
            normal_topic: 200,
            secure_topic: 404,
            private_topic: 404,
            deleted_topic: 404,
            deleted_secure_topic: 404,
            deleted_private_topic: 404,
            nonexistent: 404,
            secure_accessible_topic: 404,
          }
          include_examples "topic access responses", expected, request_json: false
        end

        context "when anonymous with login required" do
          before { SiteSetting.login_required = true }

          expected = {
            normal_topic: 302,
            secure_topic: 302,
            private_topic: 302,
            deleted_topic: 302,
            deleted_secure_topic: 302,
            deleted_private_topic: 302,
            nonexistent: 302,
            secure_accessible_topic: 302,
          }
          include_examples "topic access responses", expected, request_json: false
        end

        context "when anonymous with login required, requesting json" do
          before { SiteSetting.login_required = true }

          expected = {
            normal_topic: 403,
            secure_topic: 403,
            private_topic: 403,
            deleted_topic: 403,
            deleted_secure_topic: 403,
            deleted_private_topic: 403,
            nonexistent: 403,
            secure_accessible_topic: 403,
          }
          include_examples "topic access responses", expected, request_json: true
        end

        context "when normal user" do
          before { sign_in(user) }

          expected = {
            normal_topic: 200,
            secure_topic: 404,
            private_topic: 404,
            deleted_topic: 404,
            deleted_secure_topic: 404,
            deleted_private_topic: 404,
            nonexistent: 404,
            secure_accessible_topic: 404,
          }
          include_examples "topic access responses", expected, request_json: false
        end

        context "when allowed user" do
          before { sign_in(allowed_user) }

          expected = {
            normal_topic: 200,
            secure_topic: 200,
            private_topic: 200,
            deleted_topic: 404,
            deleted_secure_topic: 404,
            deleted_private_topic: 404,
            nonexistent: 404,
            secure_accessible_topic: 404,
          }
          include_examples "topic access responses", expected, request_json: false
        end

        context "when moderator" do
          before { sign_in(moderator) }

          expected = {
            normal_topic: 200,
            secure_topic: 404,
            private_topic: 404,
            deleted_topic: 200,
            deleted_secure_topic: 404,
            deleted_private_topic: 404,
            nonexistent: 404,
            secure_accessible_topic: 404,
          }
          include_examples "topic access responses", expected, request_json: false
        end

        context "when admin" do
          before { sign_in(admin) }

          expected = {
            normal_topic: 200,
            secure_topic: 200,
            private_topic: 200,
            deleted_topic: 200,
            deleted_secure_topic: 200,
            deleted_private_topic: 200,
            nonexistent: 404,
            secure_accessible_topic: 200,
          }
          include_examples "topic access responses", expected, request_json: false
        end
      end

      context "with detailed error pages" do
        before { SiteSetting.detailed_404 = true }

        context "when anonymous" do
          expected = {
            normal_topic: 200,
            secure_topic: 403,
            private_topic: 403,
            deleted_topic: 410,
            deleted_secure_topic: 403,
            deleted_private_topic: 403,
            nonexistent: 404,
            secure_accessible_topic: 403,
          }
          include_examples "topic access responses", expected, request_json: true
        end

        context "when anonymous with login required" do
          before { SiteSetting.login_required = true }

          expected = {
            normal_topic: 302,
            secure_topic: 302,
            private_topic: 302,
            deleted_topic: 302,
            deleted_secure_topic: 302,
            deleted_private_topic: 302,
            nonexistent: 302,
            secure_accessible_topic: 302,
          }
          include_examples "topic access responses", expected, request_json: false
        end

        context "when normal user" do
          before { sign_in(user) }

          expected = {
            normal_topic: 200,
            secure_topic: 403,
            private_topic: 403,
            deleted_topic: 410,
            deleted_secure_topic: 403,
            deleted_private_topic: 403,
            nonexistent: 404,
            secure_accessible_topic: 403,
          }
          include_examples "topic access responses", expected, request_json: true
        end

        context "when allowed user" do
          before { sign_in(allowed_user) }

          expected = {
            normal_topic: 200,
            secure_topic: 200,
            private_topic: 200,
            deleted_topic: 410,
            deleted_secure_topic: 410,
            deleted_private_topic: 410,
            nonexistent: 404,
            secure_accessible_topic: 403,
          }
          include_examples "topic access responses", expected, request_json: false
        end

        context "when moderator" do
          before { sign_in(moderator) }

          expected = {
            normal_topic: 200,
            secure_topic: 403,
            private_topic: 403,
            deleted_topic: 200,
            deleted_secure_topic: 403,
            deleted_private_topic: 403,
            nonexistent: 404,
            secure_accessible_topic: 403,
          }
          include_examples "topic access responses", expected, request_json: false
        end

        context "when admin" do
          before { sign_in(admin) }

          expected = {
            normal_topic: 200,
            secure_topic: 200,
            private_topic: 200,
            deleted_topic: 200,
            deleted_secure_topic: 200,
            deleted_private_topic: 200,
            nonexistent: 404,
            secure_accessible_topic: 200,
          }
          include_examples "topic access responses", expected, request_json: false
        end
      end
    end

    it "records a view to invalid post_number" do
      expect do
        get "/t/#{topic.slug}/#{topic.id}/#{256**4}", params: { u: user.username }
        expect(response.status).to eq(200)
      end.to change { IncomingLink.count }.by(1)
    end

    it "records incoming links" do
      expect do get "/t/#{topic.slug}/#{topic.id}", params: { u: user.username } end.to change {
        IncomingLink.count
      }.by(1)
    end

    context "with print" do
      it "doesn't renders the print view when disabled" do
        SiteSetting.max_prints_per_hour_per_user = 0

        get "/t/#{topic.slug}/#{topic.id}/print"

        expect(response).to be_forbidden
      end

      it "renders the print view when enabled" do
        SiteSetting.max_prints_per_hour_per_user = 10
        get "/t/#{topic.slug}/#{topic.id}/print", headers: { HTTP_USER_AGENT: "Rails Testing" }

        expect(response.status).to eq(200)
        body = response.body

        expect(body).to have_tag(:body, class: "crawler")
        expect(body).to_not have_tag(:meta, with: { name: "fragment" })
      end

      it "uses the application layout when there's no param" do
        SiteSetting.max_prints_per_hour_per_user = 10
        get "/t/#{topic.slug}/#{topic.id}", headers: { HTTP_USER_AGENT: "Rails Testing" }

        body = response.body

        expect(body).to have_tag(:script, with: { "data-discourse-entrypoint" => "discourse" })
        expect(body).to have_tag(:meta, with: { name: "fragment" })
      end

      context "with restricted tags" do
        let(:tag_group) { Fabricate.build(:tag_group) }
        let(:tag_group_permission) { Fabricate.build(:tag_group_permission, tag_group: tag_group) }
        let(:restricted_tag) { Fabricate(:tag) }
        let(:public_tag) { Fabricate(:tag) }

        before do
          # avoid triggering a `before_create` callback in `TagGroup` which
          # messes with permissions
          tag_group.tag_group_permissions << tag_group_permission
          tag_group.save!
          tag_group_permission.tag_group.tags << restricted_tag
          topic.tags << [public_tag, restricted_tag]
        end

        it "doesn’t expose restricted tags" do
          get "/t/#{topic.slug}/#{topic.id}/print", headers: { HTTP_USER_AGENT: "Rails Testing" }
          expect(response.body).to match(public_tag.name)
          expect(response.body).not_to match(restricted_tag.name)
        end
      end
    end

    it "records the referer for a visit arriving via redirect" do
      get "/t/#{topic.id}", headers: { HTTP_REFERER: "http://twitter.com" }
      # Simulate browsers, which preserve Referer across same-origin redirects
      follow_redirect!(headers: { "HTTP_REFERER" => "http://twitter.com" })

      link = IncomingLink.first
      expect(link.referer).to eq("http://twitter.com")
    end

    it "tracks a visit for all html requests" do
      sign_in(user)
      get "/t/#{topic.slug}/#{topic.id}"
      topic_user = TopicUser.where(user: user, topic: topic).first
      expect(topic_user.last_visited_at).to eq_time(topic_user.first_visited_at)
    end

    context "when considering for a promotion" do
      before do
        SiteSetting.tl1_requires_topics_entered = 0
        SiteSetting.tl1_requires_read_posts = 0
        SiteSetting.tl1_requires_time_spent_mins = 0
      end

      it "reviews the user for a promotion if they're new" do
        sign_in(user)
        user.update_column(:trust_level, TrustLevel[0])
        get "/t/#{topic.slug}/#{topic.id}.json"
        user.reload
        expect(user.trust_level).to eq(1)
      end
    end

    context "with filters" do
      def extract_post_stream
        json = response.parsed_body
        json["post_stream"]["posts"].map { |post| post["id"] }
      end

      fab!(:replies) { Fabricate.times(3, :post, user: post_author1, topic: topic) }

      let(:post_ids) { [topic.first_post.id, *replies.map(&:id)] }

      before { TopicView.stubs(:chunk_size).returns(2) }

      it "grabs the correct set of posts" do
        get "/t/#{topic.slug}/#{topic.id}.json"
        expect(response.status).to eq(200)
        expect(extract_post_stream).to eq(post_ids[0..1])

        get "/t/#{topic.slug}/#{topic.id}.json", params: { page: 1 }
        expect(response.status).to eq(200)
        expect(extract_post_stream).to eq(post_ids[0..1])

        get "/t/#{topic.slug}/#{topic.id}.json", params: { page: 2 }
        expect(response.status).to eq(200)
        expect(extract_post_stream).to eq(post_ids[2..3])

        post_number = topic.posts.pluck(:post_number).sort[3]
        get "/t/#{topic.slug}/#{topic.id}/#{post_number}.json"
        expect(response.status).to eq(200)
        expect(extract_post_stream).to eq(post_ids[-2..-1])

        TopicView.stubs(:chunk_size).returns(3)

        get "/t/#{topic.slug}/#{topic.id}.json", params: { page: 1 }
        expect(response.status).to eq(200)
        expect(extract_post_stream).to eq(post_ids[0..2])

        get "/t/#{topic.slug}/#{topic.id}.json", params: { page: 2 }
        expect(response.status).to eq(200)
        expect(extract_post_stream).to eq(post_ids[3..3])

        get "/t/#{topic.slug}/#{topic.id}.json", params: { page: 3 }
        expect(response).to redirect_to("/t/#{topic.slug}/#{topic.id}.json?page=2")

        TopicView.stubs(:chunk_size).returns(4)

        get "/t/#{topic.slug}/#{topic.id}.json", params: { page: 1 }
        expect(response.status).to eq(200)
        expect(extract_post_stream).to eq(post_ids[0..3])

        get "/t/#{topic.slug}/#{topic.id}.json", params: { page: 2 }
        expect(response).to redirect_to("/t/#{topic.slug}/#{topic.id}.json")
      end
    end

    context "with an external permalink on a soft-deleted topic" do
      before do
        topic.trash!(Discourse.system_user)
        Permalink.create!(
          url: "t/#{topic.slug}/#{topic.id}",
          external_url: "https://www.example.com",
        )
      end

      it "returns the external URL to XHR clients and redirects browsers" do
        [false, true].each do |detailed_errors|
          SiteSetting.detailed_404 = detailed_errors

          get "#{topic.relative_url}.json", headers: { "HTTP_X_REQUESTED_WITH" => "XMLHttpRequest" }

          expect(response.status).to eq(200)
          expect(response.headers["Discourse-Xhr-Redirect"]).to eq("true")
          expect(response.body).to eq("https://www.example.com")
        end

        SiteSetting.detailed_404 = false
        get topic.relative_url

        expect(response.status).to eq(301)
        expect(response.headers["Location"]).to eq("https://www.example.com")
      end
    end

    context "with an external permalink on a nonexistent topic" do
      let(:nonexistent_topic_id) { Topic.maximum(:id) + 1 }

      before do
        Permalink.create!(
          url: "t/old-topic/#{nonexistent_topic_id}",
          external_url: "https://www.example.com",
        )
      end

      it "returns the external URL to XHR clients and redirects browsers" do
        get "/t/old-topic/#{nonexistent_topic_id}.json",
            headers: {
              "HTTP_X_REQUESTED_WITH" => "XMLHttpRequest",
            }

        expect(response.status).to eq(200)
        expect(response.headers["Discourse-Xhr-Redirect"]).to eq("true")
        expect(response.body).to eq("https://www.example.com")

        get "/t/old-topic/#{nonexistent_topic_id}"

        expect(response.status).to eq(301)
        expect(response.headers["Location"]).to eq("https://www.example.com")
      end
    end

    context "with a branching reply tree" do
      fab!(:first_post) { Fabricate(:post, user: post_author1) }
      fab!(:topic) { first_post.topic }
      fab!(:root_reply) { Fabricate(:post, topic: topic, user: post_author2) }
      fab!(:direct_reply) do
        Fabricate(
          :post,
          topic: topic,
          user: post_author3,
          reply_to_post_number: root_reply.post_number,
        )
      end
      fab!(:sibling_reply) do
        Fabricate(
          :post,
          topic: topic,
          user: post_author4,
          reply_to_post_number: root_reply.post_number,
        )
      end
      fab!(:nested_reply) do
        Fabricate(
          :post,
          topic: topic,
          user: post_author5,
          reply_to_post_number: direct_reply.post_number,
        )
      end
      fab!(:other_root_reply) { Fabricate(:post, topic: topic, user: post_author5) }
      fab!(:other_child_reply) do
        Fabricate(
          :post,
          topic: topic,
          user: post_author4,
          reply_to_post_number: other_root_reply.post_number,
        )
      end
      fab!(:quote_reply) { Fabricate(:basic_reply, topic: topic, user: user) }
      fab!(:quoted_post_reply) do
        PostReply.create!(post_id: root_reply.id, reply_post_id: quote_reply.id)
      end

      it "returns direct and quoted replies without their descendants" do
        get "/t/#{topic.id}.json", params: { replies_to_post_number: root_reply.post_number }

        expect(response.status).to eq(200)
        expect(response.parsed_body).not_to have_key("suggested_topics")
        expect(response.parsed_body).not_to have_key("related_messages")
        expect(response.parsed_body["post_stream"]["posts"].map { |entry| entry["id"] }).to eq(
          [first_post, root_reply, direct_reply, sibling_reply, quote_reply].map(&:id),
        )
      end

      it "returns only top-level replies" do
        get "/t/#{topic.id}.json", params: { filter_top_level_replies: true }

        expect(response.status).to eq(200)
        expect(response.parsed_body).not_to have_key("suggested_topics")
        expect(response.parsed_body).not_to have_key("related_messages")
        expect(response.parsed_body["post_stream"]["posts"].map { |entry| entry["id"] }).to eq(
          [root_reply.id, other_root_reply.id],
        )
      end

      it "includes one ancestor and subsequent posts when filtering upwards" do
        get "/t/#{topic.id}.json", params: { filter_upwards_post_id: nested_reply.id }

        expect(response.status).to eq(200)
        expect(response.parsed_body).not_to have_key("suggested_topics")
        expect(response.parsed_body).not_to have_key("related_messages")
        expect(response.parsed_body["post_stream"]["posts"].map { |entry| entry["id"] }).to eq(
          [
            first_post,
            direct_reply,
            nested_reply,
            other_root_reply,
            other_child_reply,
            quote_reply,
          ].map(&:id),
        )
      end

      it "includes the configured number of ancestors when filtering upwards" do
        SiteSetting.max_reply_history = 2

        get "/t/#{topic.id}.json", params: { filter_upwards_post_id: nested_reply.id }

        expect(response.status).to eq(200)
        expect(response.parsed_body["post_stream"]["posts"].map { |entry| entry["id"] }).to eq(
          [
            first_post,
            root_reply,
            direct_reply,
            nested_reply,
            other_root_reply,
            other_child_reply,
            quote_reply,
          ].map(&:id),
        )
      end
    end

    context "when 'login required' site setting has been enabled" do
      before { SiteSetting.login_required = true }

      context "when the user is logged in" do
        before { sign_in(user) }

        it "shows the topic" do
          get "/t/#{topic.slug}/#{topic.id}.json"
          expect(response.status).to eq(200)
        end
      end

      context "when the user is not logged in" do
        let(:api_key) { Fabricate(:api_key, user: topic.user) }

        it "redirects browsers to the login page" do
          get "/t/#{topic.slug}/#{topic.id}"
          expect(response).to redirect_to login_path
        end

        it "raises a 403 for json requests" do
          get "/t/#{topic.slug}/#{topic.id}.json"
          expect(response.status).to eq(403)
        end

        it "shows the topic if valid api key is provided" do
          get "/t/#{topic.slug}/#{topic.id}.json", headers: { "HTTP_API_KEY" => api_key.key }

          expect(response.status).to eq(200)
          topic.reload
        end

        it "returns 403 for an invalid key" do
          %i[json html].each do |format|
            get "/t/#{topic.slug}/#{topic.id}.#{format}", headers: { "HTTP_API_KEY" => "bad" }

            expect(response.code.to_i).to eq(403)
            expect(response.body).to include(I18n.t("invalid_access"))
          end
        end
      end
    end

    it "is included for unlisted topics" do
      get "/t/#{invisible_topic.slug}/#{invisible_topic.id}.json"

      expect(response.headers["X-Robots-Tag"]).to eq("noindex")
    end

    it "is included for single post URLs" do
      Fabricate(:post, topic: topic)
      Fabricate(:post, topic: topic)

      get "/t/#{topic.slug}/#{topic.id}/2", headers: { "HTTP_USER_AGENT" => "Googlebot" }

      expect(response.headers["X-Robots-Tag"]).to eq("noindex")
    end

    it "is included when allow_index_in_robots_txt is set to false" do
      SiteSetting.allow_index_in_robots_txt = false

      get "/t/#{topic.slug}/#{topic.id}.json"

      expect(response.headers["X-Robots-Tag"]).to eq("noindex, nofollow")
    end

    describe "topic_noindex modifier" do
      fab!(:first_post) { Fabricate(:post, topic: topic, user: post_author1) }
      fab!(:second_post) { Fabricate(:post, topic: topic, user: post_author1) }

      let(:plugin) { Plugin::Instance.new }
      let(:modifier_args) { [] }
      let(:noindex_topic_ids) { [] }
      let(:modifier) do
        Proc.new do |noindex, modifier_topic|
          modifier_args << [noindex, modifier_topic]
          noindex || noindex_topic_ids.include?(modifier_topic.id)
        end
      end

      before { DiscoursePluginRegistry.register_modifier(plugin, :topic_noindex, &modifier) }
      after { DiscoursePluginRegistry.unregister_modifier(plugin, :topic_noindex, &modifier) }

      it "receives core's decision and the topic" do
        get "/t/#{topic.slug}/#{topic.id}.json"

        expect(response.status).to eq(200)
        expect(modifier_args).to eq([[false, topic]])
        expect(response.headers["X-Robots-Tag"]).to eq(nil)

        get "/t/#{invisible_topic.slug}/#{invisible_topic.id}.json"

        expect(response.status).to eq(200)
        expect(modifier_args.last).to eq([true, invisible_topic])
        expect(response.headers["X-Robots-Tag"]).to eq("noindex")
      end

      it "lets a plugin send noindex on every version of the topic page" do
        SiteSetting.enable_markdown_endpoints = true
        TopicView.stubs(:chunk_size).returns(1)
        noindex_topic_ids << topic.id

        [
          "/t/#{topic.slug}/#{topic.id}",
          "/t/#{topic.slug}/#{topic.id}?page=2",
          "/t/#{topic.slug}/#{topic.id}/2",
          "/t/#{topic.slug}/#{topic.id}/print",
          "/t/#{topic.slug}/#{topic.id}.json",
          "/t/#{topic.slug}/#{topic.id}.md",
        ].each do |path|
          get path, headers: { "HTTP_USER_AGENT" => "Googlebot" }

          expect(response.status).to eq(200), path
          expect(response.headers["X-Robots-Tag"]).to eq("noindex"), path
        end
      end

      it "keeps the site-wide nofollow when the site is not indexable" do
        SiteSetting.allow_index_in_robots_txt = false
        noindex_topic_ids << topic.id

        get "/t/#{topic.slug}/#{topic.id}.json"

        expect(response.headers["X-Robots-Tag"]).to eq("noindex, nofollow")

        get "/t/#{invisible_topic.slug}/#{invisible_topic.id}.json"

        expect(response.headers["X-Robots-Tag"]).to eq("noindex, nofollow")
      end
    end

    it "doesn't raise an error on a very long link" do
      get "/t/#{topic.id}.json", headers: { HTTP_REFERER: "http://#{"a" * 2000}.com" }
      expect(response.status).to eq(200)
    end

    context "when `enable_user_status` site setting is enabled" do
      fab!(:post) { Fabricate(:post, user: post_author1) }
      fab!(:topic) { post.topic }
      fab!(:post2) do
        Fabricate(
          :post,
          user: post_author2,
          topic: topic,
          raw: "I am mentioning @#{post_author1.username}.",
        )
      end

      before { SiteSetting.enable_user_status = true }

      it "does not return mentions when `enable_user_status` site setting is disabled" do
        SiteSetting.enable_user_status = false

        get "/t/#{topic.slug}/#{topic.id}.json"

        expect(response.status).to eq(200)

        json = response.parsed_body

        expect(json["post_stream"]["posts"][1]["mentioned_users"]).to eq(nil)
      end

      it "returns mentions with status" do
        post_author1.set_status!("off to dentist", "tooth")

        get "/t/#{topic.slug}/#{topic.id}.json"

        expect(response.status).to eq(200)

        json = response.parsed_body
        expect(json["post_stream"]["posts"][1]["mentioned_users"].length).to be(1)

        mentioned_user = json["post_stream"]["posts"][1]["mentioned_users"][0]
        expect(mentioned_user["id"]).to be(post_author1.id)
        expect(mentioned_user["name"]).to eq(post_author1.name)
        expect(mentioned_user["username"]).to eq(post_author1.username)

        status = mentioned_user["status"]
        expect(status).to be_present
        expect(status["emoji"]).to eq(post_author1.user_status.emoji)
        expect(status["description"]).to eq(post_author1.user_status.description)
      end

      it "returns no mentioned users for plain text or unknown usernames" do
        plain_post =
          Fabricate(:post, user: post_author2, topic: topic, raw: "Post without mentions.")
        unknown_mention =
          Fabricate(:post, user: post_author2, topic: topic, raw: "Mentioning an @unexisting_user.")

        get "#{topic.relative_url}.json"

        expect(response.status).to eq(200)
        posts = response.parsed_body["post_stream"]["posts"].index_by { |entry| entry["id"] }
        expect(posts[plain_post.id]["mentioned_users"]).to eq([])
        expect(posts[unknown_mention.id]["mentioned_users"]).to eq([])
      end
    end

    it "uses escaped fragments only when the feature is enabled" do
      SiteSetting.enable_escaped_fragments = false
      get topic.relative_url, params: { _escaped_fragment_: "true" }

      expect(response.status).to eq(200)
      expect(response.body).to have_tag(
        :script,
        with: {
          "data-discourse-entrypoint" => "discourse",
        },
      )
      expect(response.body).not_to have_tag(:meta, with: { name: "fragment" })

      SiteSetting.enable_escaped_fragments = true
      get topic.relative_url

      expect(response.body).to have_tag(
        :script,
        with: {
          "data-discourse-entrypoint" => "discourse",
        },
      )
      expect(response.body).to have_tag(:meta, with: { name: "fragment" })

      get topic.relative_url,
          params: {
            _escaped_fragment_: true,
          },
          headers: {
            HTTP_USER_AGENT: "Rails Testing",
          }

      expect(response.status).to eq(200)
      expect(response.body).to have_tag(:body, with: { class: "crawler" })
      expect(response.body).not_to have_tag(:meta, with: { name: "fragment" })
    end

    describe "clear_notifications" do
      it "correctly clears notifications if specified via cookie" do
        set_subfolder "/eviltrout"

        notification = Fabricate(:notification, user: user)
        sign_in(notification.user)

        cookies["cn"] = "2828,100,#{notification.id}"

        get "/t/#{topic.id}.json"

        expect(response.status).to eq(200)
        expect(response.cookies["cn"]).to eq(nil)
        expect(response.headers["Set-Cookie"]).to match(%r{^cn=;.*path=/eviltrout})

        notification.reload
        expect(notification.read).to eq(true)
      end

      it "correctly clears notifications if specified via header" do
        notification = Fabricate(:notification, user: user)
        sign_in(notification.user)

        get "/t/#{topic.id}.json",
            headers: {
              "Discourse-Clear-Notifications" => "2828,100,#{notification.id}",
            }

        expect(response.status).to eq(200)
        notification.reload
        expect(notification.read).to eq(true)
      end
    end

    describe "read only header" do
      it "returns a readonly header if the site is read only" do
        Discourse.received_postgres_readonly!
        get "/t/#{topic.id}.json"
        expect(response.status).to eq(200)
        expect(response.headers["Discourse-Readonly"]).to eq("true")
      end
    end

    context "when the first post is hidden" do
      fab!(:hidden_topic) do
        Fabricate(:post, user: post_author1, raw: "this is the secret hidden body text").topic
      end
      fab!(:visible_reply) do
        Fabricate(
          :post,
          topic: hidden_topic,
          post_number: 2,
          user: post_author1,
          raw: "this reply is perfectly visible",
        )
      end

      let(:bot_user_agent) do
        "Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)"
      end

      before do
        hidden_topic.update_excerpt(hidden_topic.first_post.excerpt_for_topic)
        hidden_topic.first_post.hide!(PostActionType.types[:off_topic])
      end

      it "does not leak the hidden first post body in the crawler meta description" do
        get hidden_topic.relative_url, env: { "HTTP_USER_AGENT" => bot_user_agent }

        expect(response.status).to eq(200)
        expect(response.body).not_to include(hidden_topic.first_post.raw)
      end

      it "does not leak the hidden first post body when a crawler requests a visible reply" do
        get "#{hidden_topic.relative_url}/2", env: { "HTTP_USER_AGENT" => bot_user_agent }

        expect(response.status).to eq(200)
        expect(response.body).not_to include(hidden_topic.first_post.raw)
        expect(response.body).to include(visible_reply.raw)
      end

      it "does not leak the hidden first post body in the regular HTML description when requesting a visible reply" do
        get "#{hidden_topic.relative_url}/2"

        expect(response.status).to eq(200)
        expect(response.body).not_to include(hidden_topic.first_post.raw)
      end

      it "includes the first post excerpt for a viewer who can see hidden posts" do
        sign_in(admin)

        get hidden_topic.relative_url

        expect(response.status).to eq(200)
        description = Nokogiri.HTML5(response.body).at_css("meta[name='description']")["content"]
        expect(description).to include(hidden_topic.first_post.raw)
      end
    end

    context "when a reply is hidden" do
      fab!(:reply_topic) do
        Fabricate(:post, user: post_author1, raw: "the first post visible body text").topic
      end
      fab!(:hidden_reply) do
        Fabricate(
          :post,
          topic: reply_topic,
          post_number: 2,
          user: post_author1,
          raw: "this is the secret hidden reply text",
        )
      end

      let(:bot_user_agent) do
        "Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)"
      end

      before do
        reply_topic.update_excerpt(reply_topic.first_post.excerpt_for_topic)
        hidden_reply.hide!(PostActionType.types[:off_topic])
      end

      it "keeps the visible first post excerpt but not the hidden reply in crawler metadata" do
        get "#{reply_topic.relative_url}/2", env: { "HTTP_USER_AGENT" => bot_user_agent }

        expect(response.status).to eq(200)
        expect(response.body).not_to include(hidden_reply.raw)
        description = Nokogiri.HTML5(response.body).at_css("meta[name='description']")["content"]
        expect(description).to include(reply_topic.first_post.raw)
      end
    end

    describe "image only topic" do
      it "uses image alt tag for meta description" do
        post =
          Fabricate(
            :post,
            user: post_author1,
            raw: "![image_description|690x405](upload://sdtr5O5xaxf0iEOxICxL36YRj86.png)",
          )

        get post.topic.url

        body = response.body
        expect(body).to have_tag(
          :meta,
          with: {
            name: "description",
            content: "[image_description]",
          },
        )
      end

      it "uses image cdn url for schema markup" do
        set_cdn_url("http://cdn.localhost")
        post = Fabricate(:post_with_uploaded_image, user: post_author1)
        CookedPostProcessor.new(post).update_post_image

        get post.topic.url

        body = response.body
        expect(body).to have_tag(:link, with: { itemprop: "image", href: post.image_url })
      end
    end

    context "with multiple chunks of posts" do
      fab!(:replies) { Fabricate.times(3, :post, topic: topic, user: post_author1) }

      before { TopicView.stubs(:chunk_size).returns(2) }

      it "includes suggested topics only in the last chunk" do
        get "#{topic.relative_url}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body).not_to have_key("suggested_topics")

        get "#{topic.relative_url}/#{replies.last.post_number}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body).to have_key("suggested_topics")
      end

      it "includes the suggested topics' categories when category lazy-loading is enabled" do
        SiteSetting.lazy_load_categories_groups = Group::AUTO_GROUPS[:anonymous_users].to_s
        dest_topic.update!(category: category)

        get "#{topic.relative_url}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body).not_to have_key("suggested_topics")
        expect(response.parsed_body["categories"].map { |entry| entry["id"] }).to contain_exactly(
          topic.category_id,
        )

        get "#{topic.relative_url}/#{replies.last.post_number}.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body).to have_key("suggested_topics")
        expect(response.parsed_body["categories"].map { |entry| entry["id"] }).to contain_exactly(
          topic.category_id,
          category.id,
        )
      end
    end
  end
end
