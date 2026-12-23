# frozen_string_literal: true

RSpec.describe "Blog publication", type: :request do
  fab!(:admin)
  fab!(:user)
  fab!(:category)
  fab!(:drafts) { Fabricate(:private_category, group: Group[:staff]) }
  fab!(:topic) { Fabricate(:topic, category: drafts, user: admin) }
  fab!(:first_post) do
    Fabricate(
      :post,
      topic: topic,
      user: admin,
      raw: "A private article that is not yet ready for the world.",
    )
  end

  before { enable_blog!(category: category, drafts: drafts) }

  describe "GET /blog-editor.json" do
    it "requires staff access" do
      get "/blog-editor.json"
      expect(response.status).to eq(403)
      sign_in(user)
      get "/blog-editor.json"
      expect(response.status).to eq(403)
    end

    it "serves the blog under /blog when the blog URL is the forum's own hostname" do
      update_default_blog(url: "https://test.localhost")
      sign_in(admin)
      get "/blog-editor.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["blog_url"]).to eq("#{Discourse.base_url}/blog")
    end

    it "renders an anonymous login shell without exposing draft data" do
      get "/blog-editor"
      expect(response.status).to eq(200)
      expect(response.body).not_to include(topic.title)
      get "/blog-editor.json"
      expect(response.status).to eq(403)
    end

    it "reports anonymous upload restrictions without exposing the public blog" do
      publication = Blog::Publication.for_topic(topic)
      publish_blog_draft(publication, admin)
      SiteSetting.prevent_anons_from_downloading_files = true

      get "https://blog.example.com#{publication.path}"
      expect(response.status).to eq(404)
      expect(publication.reload).not_to be_publicly_visible

      get "https://test.localhost/session/#{admin.encoded_username}/become"
      get "https://test.localhost/blog-editor.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["error"]).to eq(I18n.t("blog.errors.anonymous_uploads"))

      post "https://test.localhost/blog-editor/publications/#{topic.id}/publish.json"
      expect(response.status).to eq(400)
    end

    it "lists only editorial topics" do
      Fabricate(:topic)
      sign_in(admin)
      get "/blog-editor.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["topics"].map { |entry| entry["id"] }).to contain_exactly(
        topic.id,
      )
      expect(response.parsed_body["error"]).to be_nil
    end
  end

  describe "PUT /blog-editor/publications/:topic_id" do
    before { sign_in(admin) }

    it "rejects paths reserved by routing" do
      %w[/sitemap /images/story /font/story /plugins/story /about].each do |path|
        put "/blog-editor/publications/#{topic.id}.json", params: { publication: { path: path } }
        expect(response.status).to eq(422)
      end
      expect(Blog::Publication.where(topic_id: topic.id)).not_to exist
    end

    it "rejects null metadata and invalid dates without a database error" do
      [
        { excerpt: nil },
        { featured: nil },
        { published_at: "not-a-date" },
        { published_at: 1.day.from_now.iso8601 },
      ].each do |attributes|
        put "/blog-editor/publications/#{topic.id}.json",
            params: {
              publication: attributes,
            },
            as: :json
        expect(response.status).to eq(422)
      end
    end

    it "makes a drafts category that ordinary groups can read private again" do
      group = Fabricate(:group)
      drafts.set_permissions(group.name => :full, :staff => :full)
      drafts.save!
      put "/blog-editor/publications/#{topic.id}.json",
          params: {
            publication: {
              excerpt: "A draft",
            },
          }
      expect(response.status).to eq(200)
      expect(drafts.reload.category_groups.pluck(:group_id)).to contain_exactly(
        Group::AUTO_GROUPS[:staff],
      )
    end
  end

  describe "GET /blog-editor/preview/:topic_id" do
    it "allows a staff-only uncached preview without publishing" do
      design =
        create_blog_theme(
          {
            "name" => "Spec design",
            "accent_color" => "d64b2a",
            "paper_color" => "f5f0e6",
            "ink_color" => "19382d",
            "css" => "",
            "javascript" => "window.blogOnly = true;",
          },
          user: admin,
        )
      activate_blog_theme(design, user: admin)

      get "/blog-editor/preview/#{topic.id}"
      expect(response.status).to eq(404)
      sign_in(admin)
      get "/blog-editor/preview/#{topic.id}"
      expect(response.status).to eq(200)
      expect(response.body).to include(first_post.cooked)
      expect(Nokogiri.HTML5(response.body).at_css("script[data-blog-custom-script]")).to be_nil
      expect(response.headers["X-Robots-Tag"]).to include("noindex")
      expect(response.headers["Cache-Control"]).to include("no-store")
      expect(Blog::Publication.where(topic_id: topic.id)).not_to exist
      expect(topic.reload.category_id).to eq(drafts.id)
    end
  end

  describe "POST /blog-editor/publications/:topic_id/publish" do
    it "publishes a private draft, serves it on the blog host, and preserves the discussion" do
      sign_in(admin)
      put "/blog-editor/publications/#{topic.id}.json",
          params: {
            publication: {
              path: "/first-story",
              excerpt: "A careful introduction",
            },
          }
      expect(response.status).to eq(200)
      post "/blog-editor/publications/#{topic.id}/submit.json"
      expect(response.status).to eq(200)
      revision_id = response.parsed_body.dig("submitted_revision", "id")
      post "/blog-editor/publications/#{topic.id}/approve.json",
           params: {
             revision_id: revision_id,
           }
      expect(response.status).to eq(200)
      post "/blog-editor/publications/#{topic.id}/publish.json",
           params: {
             revision_id: revision_id,
           }
      expect(response.status).to eq(200)
      publication = Blog::Publication.find_by!(topic_id: topic.id)
      expect(publication.discussion_topic.reload.category_id).to eq(category.id)
      expect(publication).to be_publicly_visible
      expect(TopicView.new(publication.discussion_topic_id).canonical_path).to eq(publication.url)

      get "https://blog.example.com/first-story"
      expect(response.status).to eq(200)
      html = Nokogiri.HTML5(response.body)
      expect(html.at_css('link[rel="canonical"]')["href"]).to eq(publication.url)
      expect(html.at_css("#discourse-comments")["data-topic-id"]).to eq(
        publication.discussion_topic_id.to_s,
      )
      expect(html.at_css(".blog-article__body").text).to include(first_post.raw)
      expect(response.headers["Cache-Control"]).to include("no-store")
    end

    it "rejects unrelated topics and normal users" do
      sign_in(admin)
      other_topic = Fabricate(:topic)
      post "/blog-editor/publications/#{other_topic.id}/publish.json"
      expect(response.status).to eq(403)
      sign_in(user)
      post "/blog-editor/publications/#{topic.id}/publish.json"
      expect(response.status).to eq(403)
      expect(topic.reload.category_id).to eq(drafts.id)
    end

    it "fails closed when the draft category is public" do
      SiteSetting.blog_drafts_category = category.id
      sign_in(admin)
      post "/blog-editor/publications/#{topic.id}/publish.json"
      expect(response.status).to eq(403)
      expect(topic.reload.category_id).to eq(drafts.id)
    end
  end

  describe "GET blog articles and feeds" do
    let!(:publication) do
      publication = Blog::Publication.for_topic(topic)
      update_blog_metadata(publication, admin, path: "/private-to-public")
      publish_blog_draft(publication, admin)
    end

    it "uses an article's meta description and canonical URL, and keeps syndicated articles out of the sitemap" do
      update_blog_metadata(
        publication,
        admin,
        meta_description: "For search engines.",
        canonical_url: "https://example.com/original",
      )
      publish_blog_draft(publication, admin)

      get publication.url
      html = Nokogiri.HTML5(response.body)
      expect(html.at_css('meta[name="description"]')["content"]).to eq("For search engines.")
      expect(html.at_css('meta[property="og:description"]')["content"]).to eq("For search engines.")
      expect(html.at_css('link[rel="canonical"]')["href"]).to eq("https://example.com/original")
      expect(html.at_css('meta[property="og:url"]')["content"]).to eq(
        "https://example.com/original",
      )
      schema = JSON.parse(html.at_css('script[type="application/ld+json"]').text)
      expect(schema["description"]).to eq("For search engines.")
      expect(TopicView.new(publication.discussion_topic_id).canonical_path).to eq(
        "https://example.com/original",
      )

      get "https://blog.example.com/sitemap.xml"
      expect(response.body).not_to include(publication.url)
    end

    it "leaves a live article's topic out of the forum sitemap until the article is unpublished" do
      other_topic = Fabricate(:topic, category:)

      expect(Sitemap.indexable_topics).to include(other_topic)
      expect(Sitemap.indexable_topics).not_to include(publication.discussion_topic)

      unpublish_blog_article(publication, admin)

      expect(Sitemap.indexable_topics).to include(publication.discussion_topic)
    end

    it "shows an article's cover above the body and uses it for link previews" do
      cover = Fabricate(:upload, user: admin, width: 1200, height: 630)
      update_blog_metadata(
        publication,
        admin,
        cover_upload_id: cover.id,
        cover_alt: "A lighthouse at dusk",
      )
      publish_blog_draft(publication, admin)

      get publication.url
      html = Nokogiri.HTML5(response.body)
      image = html.at_css('figure[class$="cover"] img')
      expect(image["src"]).to eq(UrlHelper.absolute(cover.url))
      expect(image["alt"]).to eq("A lighthouse at dusk")
      expect(image["width"]).to eq("1200")
      expect(html.at_css('meta[property="og:image"]')["content"]).to eq(
        UrlHelper.absolute(cover.url),
      )
      expect(html.at_css('meta[property="og:image:alt"]')["content"]).to eq("A lighthouse at dusk")
    end

    it "preserves historical canonical paths through publishing and corrections" do
      paths = %w[
        /archive/2011/03/30/How+I+learned+to+write+my+own+ORM
        /archive/2009/01/02/My+server+just+died%2C+long+live+my+new+VPS
        /archive/2008/06/06/video_browser_past_present_and_future
        /archive/2011/09/08/Extending+the+ASP.NET+error+page
        /blog/archive/2007/02/16/7.aspx
      ]
      previous_url = publication.url

      paths.each do |path|
        update_blog_metadata(publication, admin, path: path)
        publish_blog_draft(publication, admin)

        get "https://blog.example.com#{path}"
        expect(response.status).to eq(200)
        html = Nokogiri.HTML5(response.body)
        expect(html.at_css('link[rel="canonical"]')["href"]).to eq(
          "https://blog.example.com#{path}",
        )
        expect(html.at_css(".blog-article__body").text).to include(first_post.raw)
        expect(html.at_css("#discussion #comments")).to be_present

        get previous_url
        expect(response).to redirect_to("https://blog.example.com#{path}")
        expect(response.status).to eq(301)
        previous_url = publication.url
      end

      unpublish_blog_article(publication, admin)
      paths.each do |path|
        get "https://blog.example.com#{path}"
        expect(response.status).to eq(404)
      end
    end

    it "permanently redirects legacy index and feed endpoints on the blog host" do
      {
        "/posts" => "/",
        "/posts.rss" => "/feed.xml",
        "/posts.atom" => "/feed.xml",
        "/rss" => "/feed.xml",
        "/rss/" => "/feed.xml",
        "/feed" => "/feed.xml",
        "/feed/" => "/feed.xml",
        "/page/1" => "/",
        "/page/3/" => "/?page=3",
      }.each do |path, target|
        get "https://blog.example.com#{path}"
        expect(response.status).to eq(301)
        expect(response).to redirect_to("https://blog.example.com#{target}")
      end
    end

    it "serves an article link with a trailing slash under the stored canonical path" do
      get "https://blog.example.com#{publication.path}/"
      expect(response.status).to eq(200)
      html = Nokogiri.HTML5(response.body)
      expect(html.at_css('link[rel="canonical"]')["href"]).to eq(publication.url)
    end

    it "redirects other old links on the blog host through permalinks" do
      Permalink.create!(url: "author/jo", external_url: "https://blog.example.com/")
      Permalink.create!(url: "contact", topic_id: publication.discussion_topic_id)
      Permalink.create!(url: "forum", external_url: "/")
      Permalink.create!(url: "tag/old-slug", external_url: "https://blog.example.com/tag/news")
      Permalink.create!(url: "private", topic_id: Fabricate(:topic, category: drafts).id)

      %w[/author/jo /author/jo/].each do |path|
        get "https://blog.example.com#{path}"
        expect(response.status).to eq(301)
        expect(response).to redirect_to("https://blog.example.com/")
      end

      get "https://blog.example.com/contact"
      expect(response.status).to eq(301)
      expect(response).to redirect_to(
        "#{Discourse.base_url}#{publication.discussion_topic.relative_url}",
      )

      get "https://blog.example.com/forum"
      expect(response.status).to eq(301)
      expect(response).to redirect_to("#{Discourse.base_url}/")

      get "https://blog.example.com/tag/old-slug"
      expect(response.status).to eq(301)
      expect(response).to redirect_to("https://blog.example.com/tag/news")

      %w[/private /author/someone-else /tag/unknown].each do |path|
        get "https://blog.example.com#{path}"
        expect(response.status).to eq(404)
      end
    end

    it "preserves the configured blog host when it is not a database hostname alias" do
      RailsMultisite::ConnectionManagement.stubs(:current_db_hostnames).returns(["test.localhost"])

      get "https://blog.example.com#{publication.path}",
          headers: {
            "X-Forwarded-Host" => "untrusted.example.com",
          }

      expect(request.env["HTTP_HOST"]).to eq("blog.example.com")
      expect(request.env["HTTP_X_FORWARDED_HOST"]).to be_nil
      expect(response.status).to eq(200)
      expect(response.body).to include(publication.url)
    end

    it "supports an explicit default port and rejects other ports" do
      RailsMultisite::ConnectionManagement.stubs(:current_db_hostnames).returns(["test.localhost"])

      get publication.path, headers: { "Host" => "blog.example.com:443" }
      expect(request.env["HTTP_HOST"]).to eq("blog.example.com:443")
      expect(response.body).to include(publication.url)

      get publication.path, headers: { "Host" => "blog.example.com:444" }
      expect(request.env["HTTP_HOST"]).to eq("test.localhost")
      expect(response.body).not_to include(publication.url)
    end

    it "continues rewriting untrusted hosts to the discussion host" do
      RailsMultisite::ConnectionManagement.stubs(:current_db_hostnames).returns(["test.localhost"])

      get "https://untrusted.example.com#{publication.path}",
          headers: {
            "X-Forwarded-Host" => "blog.example.com",
          }

      expect(request.env["HTTP_HOST"]).to eq("test.localhost")
      expect(request.env["HTTP_X_FORWARDED_HOST"]).to be_nil
      expect(response.body).not_to include(publication.url)
    end

    it "exposes only published articles across the homepage, archive, feed and sitemap" do
      unpublished = Fabricate(:topic, category: category)
      %w[/ /archive /feed.xml /sitemap.xml].each do |path|
        get "https://blog.example.com#{path}"
        expect(response.status).to eq(200)
        expect(response.body).to include(publication.url)
        expect(response.body).not_to include(unpublished.title)
      end
    end

    it "serves robots, the About page, and tag pages from the same published set" do
      update_default_blog(about: "We publish **field notes** from the team.")
      DiscourseTagging.tag_topic_by_names(
        publication.discussion_topic,
        Guardian.new(admin),
        ["field-notes"],
      )

      get "https://blog.example.com/robots.txt"
      expect(response.status).to eq(200)
      expect(response.body).to include("Sitemap: https://blog.example.com/sitemap.xml")

      get "https://blog.example.com/about"
      expect(response.status).to eq(200)
      expect(response.body).to include("<strong>field notes</strong>")
      expect(response.body).not_to include(publication.url)

      get "https://blog.example.com/tag/field-notes"
      expect(response.status).to eq(200)
      expect(response.body).to include(publication.url)

      Tag.find_by(name: "field-notes").update!(description: "Dispatches from **the field**.")
      get "https://blog.example.com/tag/field-notes"
      expect(response.body).to include("<strong>the field</strong>")
      expect(response.body).to include(
        '<meta name="description" content="Dispatches from the field.">',
      )

      get "https://blog.example.com/tag/some-other-tag"
      expect(response.status).to eq(404)
    end

    it "lists an author's articles on their author page, linked from the byline" do
      admin.update!(name: "Ada Writer", username: "ada.writer")
      admin.user_profile.update!(bio_raw: "Writes about **the field**.")
      author_url = "https://blog.example.com/author/ada.writer"

      get publication.url
      html = Nokogiri.HTML5(response.body)
      expect(html.at_css(%(a[href="#{author_url}"])).text).to eq(
        publication.article.data["author_name"],
      )
      schema = JSON.parse(html.at_css('script[type="application/ld+json"]').text)
      expect(schema["author"]["url"]).to eq(author_url)

      get "https://blog.example.com/author/Ada.Writer/"
      expect(response.status).to eq(200)
      html = Nokogiri.HTML5(response.body)
      expect(html.at_css("h1").text).to eq("Ada Writer")
      expect(html.at_css("img.blog__author-avatar")["src"]).to end_with("/240.png")
      expect(html.at_css(".blog__description strong").text).to eq("the field")
      expect(html.at_css('link[rel="canonical"]')["href"]).to eq(author_url)
      expect(response.body).to include(publication.url)
      expect(html.at_css('meta[name="description"]')["content"]).to eq("Writes about the field.")

      update_default_blog(description: "Notes from the team.")
      SiteSetting.hide_user_profiles_from_public = true
      get author_url
      expect(response.status).to eq(200)
      expect(response.body).not_to include("Writes about")
      expect(Nokogiri.HTML5(response.body).at_css(".blog__description").text).to be_blank

      get "https://blog.example.com/author/#{user.username}"
      expect(response.status).to eq(404)
    end

    it "hides a deactivated author's bio, as their public profile does" do
      admin.user_profile.update!(bio_raw: "Writes about **the field**.")
      admin.deactivate(Discourse.system_user)

      get "https://blog.example.com/author/#{admin.username}"

      expect(response.status).to eq(200)
      expect(response.body).not_to include("Writes about")
    end

    it "serves a standalone page at its path while leaving it out of listings and the feed" do
      update_blog_metadata(publication, admin, page: true)
      publish_blog_draft(publication, admin)

      get publication.url
      expect(response.status).to eq(200)
      html = Nokogiri.HTML5(response.body)
      expect(html.at_css("h1").text).to eq(publication.article.title)
      expect(html.at_css("#discussion")).to be_nil
      expect(html.at_css('a[href*="/author/"]')).to be_nil
      expect(html.at_css('meta[property="og:type"]')["content"]).to eq("website")
      expect(JSON.parse(html.at_css('script[type="application/ld+json"]').text)["@type"]).to eq(
        "WebPage",
      )

      theme =
        create_blog_theme(
          {
            "name" => "Pages",
            "accent_color" => "d64b2a",
            "paper_color" => "f5f0e6",
            "ink_color" => "19382d",
            "css" => "",
            "javascript" => "",
            "template_page" => "<p id=custom>{{ article.title }}</p>",
          },
          user: admin,
        )
      activate_blog_theme(theme, user: admin)
      get publication.url
      expect(Nokogiri.HTML5(response.body).at_css("#custom").text).to eq(publication.article.title)

      %w[/ /archive /feed.xml].each do |path|
        get "https://blog.example.com#{path}"
        expect(response.body).not_to include(publication.url)
      end

      get "https://blog.example.com/sitemap.xml"
      expect(response.body).to include(publication.url)
    end

    it "credits co-authors in the byline and lists the article on their author pages" do
      co_author = Fabricate(:user, name: "Bea Coauthor")
      update_blog_metadata(publication, admin, co_authors: co_author.username)
      publish_blog_draft(publication, admin)
      co_author_url = "https://blog.example.com/author/#{co_author.username_lower}"

      [publication.url, "https://blog.example.com/"].each do |url|
        get url
        link = Nokogiri.HTML5(response.body).at_css(%(a[href="#{co_author_url}"]))
        expect(link.text).to eq("Bea Coauthor")
        expect(link.parent.text).to include(
          "#{publication.article.data["author_name"]} and Bea Coauthor",
        )
      end

      get co_author_url
      expect(response.status).to eq(200)
      expect(response.body).to include(publication.url)
    end

    it "shows usernames on articles, listings and author pages when names are disabled" do
      co_author = Fabricate(:user, name: "Bea Coauthor")
      update_blog_metadata(publication, admin, co_authors: co_author.username)
      publish_blog_draft(publication, admin)
      SiteSetting.enable_names = false

      [publication.url, "https://blog.example.com/"].each do |url|
        get url
        links = Nokogiri.HTML5(response.body).css('a[href*="/author/"]')
        expect(links.map(&:text)).to eq([admin.username, co_author.username])
        expect(response.body).not_to include(admin.name, co_author.name)
      end

      get "https://blog.example.com/author/#{co_author.username}"
      expect(Nokogiri.HTML5(response.body).at_css("h1").text).to eq(co_author.username)
      expect(response.body).not_to include(admin.name, co_author.name)
    end

    it "credits a group as the author and gives it an author page" do
      team = Fabricate(:group, name: "team", full_name: "Discourse Team", bio_raw: "We **ship**.")
      update_blog_metadata(publication, admin, author: "team")
      publish_blog_draft(publication, admin)
      team_url = "https://blog.example.com/author/team"

      get publication.url
      byline = Nokogiri.HTML5(response.body).at_css(%(a[href="#{team_url}"])).parent
      expect(byline.text).to eq("Discourse Team")

      get team_url
      html = Nokogiri.HTML5(response.body)
      expect(html.at_css("h1").text).to eq("Discourse Team")
      expect(html.at_css("img.blog__author-avatar")["src"]).to be_present
      expect(html.at_css(".blog__description strong").text).to eq("ship")
      expect(response.body).to include(publication.url)

      team.update!(visibility_level: Group.visibility_levels[:members])
      get team_url
      expect(response.status).to eq(200)
      expect(response.body).not_to include("ship")
    end

    it "shows no byline for an article the system user owns" do
      publication.discussion_topic.update!(user: Discourse.system_user)

      [publication.url, "https://blog.example.com/"].each do |url|
        get url
        html = Nokogiri.HTML5(response.body)
        expect(html.at_css('a[href*="/author/"]')).to be_nil
        expect(html.text).not_to include(publication.article.data["author_name"])
      end

      get "https://blog.example.com/author/#{Discourse.system_user.username}"
      expect(response.status).to eq(404)
    end

    it "leads the homepage with featured articles" do
      featured_topic = Fabricate(:topic, category: drafts, user: admin)
      Fabricate(
        :post,
        topic: featured_topic,
        user: admin,
        raw: "A featured story for the homepage.",
      )
      featured = Blog::Publication.for_topic(featured_topic)
      featured.path = "/featured-story"
      update_blog_metadata(featured, admin, featured: true)
      publish_blog_draft(featured, admin)

      get "https://blog.example.com/"

      expect(response.status).to eq(200)
      body = response.body
      expect(body.index(featured.url)).to be < body.index(publication.url)
      expect(body).to include("<span class=\"blog__badge\">#{I18n.t("blog.featured")}</span>")
    end

    it "withdraws all public surfaces immediately when the category becomes private" do
      publication.discussion_topic.update!(category: drafts)
      get "https://blog.example.com#{publication.path}"
      expect(response.status).to eq(404)
      %w[/ /feed.xml /sitemap.xml].each do |path|
        get "https://blog.example.com#{path}"
        expect(response.body).not_to include(topic.title)
      end
      expect(TopicView.new(topic.id, admin).canonical_path).not_to eq(publication.url)
    end

    it "withdraws a hidden or deleted first post even for an editor" do
      sign_in(admin)
      publication.discussion_topic.first_post.update!(hidden: true)
      get "https://blog.example.com#{publication.path}"
      expect(response.status).to eq(404)
      publication.discussion_topic.first_post.update!(hidden: false, deleted_at: Time.current)
      get "https://blog.example.com#{publication.path}"
      expect(response.status).to eq(404)
    end

    it "does not publish topics from subcategories" do
      child = Fabricate(:category, parent_category: category)
      publication.discussion_topic.update!(category: child)
      get "https://blog.example.com#{publication.path}"
      expect(response.status).to eq(404)
    end

    it "retains old article paths as redirects and prevents taking another article path" do
      update_blog_metadata(publication, admin, path: "/renamed-story")
      publish_blog_draft(publication, admin)
      get "https://blog.example.com/private-to-public"
      expect(response.status).to eq(301)
      expect(response.location).to eq(publication.url)
      host! "test.localhost"
      another = Fabricate(:topic, category: drafts)
      Fabricate(:post, topic: another)
      sign_in(admin)
      put "/blog-editor/publications/#{another.id}.json",
          params: {
            publication: {
              path: "/private-to-public",
            },
          }
      expect(response.status).to eq(422)
    end

    it "keeps later draft edits private until an approved revision is published" do
      topic.update!(title: "An article with <script>alert(1)</script>")
      first_post.revise(admin, raw: "An updated article, now ready for everyone to read.")
      get "https://blog.example.com#{publication.path}"
      expect(response.status).to eq(200)
      html = Nokogiri.HTML5(response.body)
      expect(html.at_css(".blog-article__body").text).not_to include(first_post.reload.raw)
      publish_blog_draft(publication, admin)
      get "https://blog.example.com#{publication.path}"
      html = Nokogiri.HTML5(response.body)
      expect(html.at_css(".blog-article__body").text).to include(first_post.raw)
      expect(html.css("h1 script")).to be_empty
    end

    it "supports stable dated paths, title search, and empty feeds" do
      update_blog_metadata(publication, admin, path: "/archive/2026/09/08/a-story")
      get "https://blog.example.com#{publication.path}"
      expect(response.status).to eq(200)
      get "https://blog.example.com/archive", params: { q: topic.title }
      expect(response.status).to eq(200)
      expect(response.body).to include(publication.url)
      expect(response.headers["X-Robots-Tag"]).to eq("noindex")
      unpublish_blog_article(publication, admin)
      get "https://blog.example.com/feed.xml"
      expect(response.status).to eq(200)
      expect(Nokogiri.XML(response.body).xpath("//item")).to be_empty
    end

    it "keeps core shared drafts private even if moved into the blog category" do
      SharedDraft.create!(topic: publication.discussion_topic, category: category)
      get "https://blog.example.com#{publication.path}"
      expect(response.status).to eq(404)
      expect(response.body).not_to include(topic.title)
    end

    it "avoids prompting for the first reply on a closed empty discussion" do
      publication.discussion_topic.update!(closed: true)
      get "https://blog.example.com#{publication.path}"
      expect(response.status).to eq(200)
      expect(response.body).to include(I18n.t("blog.discussion_closed"))
      expect(Nokogiri.HTML5(response.body).at_css("#discourse-comments")).to be_nil
    end

    it "preserves page-specific discussion canonicals" do
      expect(TopicView.new(publication.discussion_topic_id, nil, page: 2).canonical_path).not_to eq(
        publication.url,
      )
      get publication.discussion_topic.relative_url
      expect(response.status).to eq(200)
      expect(Nokogiri.HTML5(response.body).at_css('link[rel="canonical"]')["href"]).to eq(
        publication.url,
      )
    end

    it "keeps drafts off normal anonymous discussion endpoints" do
      topic.update!(category: drafts)
      get "/t/#{topic.slug}/#{topic.id}.json"
      expect(response.status).to eq(404)
      get "/latest.json"
      expect(
        response.parsed_body["topic_list"]["topics"].map { |entry| entry["id"] },
      ).not_to include(topic.id)
    end

    it "keeps core routes on the discussion host" do
      get "/about.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body).to have_key("about")
      get "/blog-editor.json"
      expect(response.status).to eq(403)
      get "https://blog.example.com/blog-editor.json"
      expect(response.status).to eq(404)
    end

    it "fails closed on private sites and secure uploads" do
      setup_s3
      SiteSetting.secure_uploads = true
      get "https://blog.example.com#{publication.path}"
      expect(response.status).to eq(404)
      expect(publication.reload).not_to be_publicly_visible
    end
  end

  describe "DELETE /blog-editor/publications/:topic_id" do
    it "withdraws the blog without privatizing the discussion" do
      publication = Blog::Publication.for_topic(topic)
      publish_blog_draft(publication, admin)
      sign_in(admin)
      delete "/blog-editor/publications/#{topic.id}.json"
      expect(response.status).to eq(204)
      expect(publication.discussion_topic.reload.category_id).to eq(category.id)
      expect(publication.reload).not_to be_publicly_visible
      expect(TopicView.new(publication.discussion_topic_id).canonical_path).not_to eq(
        publication.url,
      )
      get "https://blog.example.com#{publication.path}"
      expect(response.status).to eq(404)
    end
  end

  describe "POST /blog-editor/publications/:topic_id/return-to-drafts" do
    it "returns an article without replies to private drafts" do
      publication = Blog::Publication.for_topic(topic)
      publish_blog_draft(publication, admin)
      sign_in(admin)
      post "/blog-editor/publications/#{topic.id}/return-to-drafts.json"
      expect(response.status).to eq(204)
      expect(topic.reload.category_id).to eq(drafts.id)
      expect(publication.reload).not_to be_published
    end

    it "preserves public access to other people's replies" do
      publication = Blog::Publication.for_topic(topic)
      publish_blog_draft(publication, admin)
      reply = Fabricate(:post, topic: publication.discussion_topic, user: user)
      sign_in(admin)
      post "/blog-editor/publications/#{topic.id}/return-to-drafts.json"
      expect(response.status).to eq(204)
      expect(publication.discussion_topic.reload.category_id).to eq(category.id)
      expect(reply.reload.topic_id).to eq(publication.discussion_topic_id)
    end
  end
end
