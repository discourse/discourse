# frozen_string_literal: true

RSpec.describe "Blog themes", type: :request do
  fab!(:admin)
  fab!(:moderator)
  fab!(:category)
  fab!(:topic) { Fabricate(:topic, category: category) }
  fab!(:first_post) { Fabricate(:post, topic: topic) }

  let(:attributes) do
    {
      name: "Quiet draft",
      accent_color: "112233",
      paper_color: "fafafa",
      ink_color: "222222",
      css: ".blog { letter-spacing: 0.1px; }",
      javascript: 'document.body.dataset.themePreview = "yes";',
    }
  end

  before do
    enable_blog!(category: category)
    https!
  end

  it "previews custom templates, freezes activation, and retains the safe-mode escape hatch" do
    get "https://test.localhost/session/#{admin.encoded_username}/become"
    custom =
      attributes.merge(
        template_index: "<h1 data-custom-liquid>{{ site.title }}</h1>",
        template_layout: "<div data-custom-layout>{{ content_html }}</div>",
      )
    post "https://test.localhost/admin/plugins/blog/themes.json", params: { theme: custom }
    expect(response.status).to eq(201)
    draft = response.parsed_body
    get "https://blog.example.com/"
    expect(response.body).not_to include("data-custom-liquid")
    get draft["preview_url"]
    expect(response.body).to include("data-custom-liquid", "data-custom-layout")
    expect(response.headers["Cache-Control"]).to include("no-store")
    post "https://test.localhost/admin/plugins/blog/themes/#{draft["id"]}/activate.json",
         params: {
           revision: 1,
         }
    expect(response.status).to eq(200)
    put "https://test.localhost/admin/plugins/blog/themes/#{draft["id"]}.json",
        params: {
          theme: custom.merge(template_index: "Changed draft only"),
          revision: 1,
        }
    expect(response.status).to eq(200)
    get "https://blog.example.com/"
    expect(response.body).to include("data-custom-liquid")
    expect(response.body).not_to include("Changed draft only")
    get "https://blog.example.com/", params: { blog_safe_mode: 1 }
    expect(response.body).not_to include("data-custom-liquid", "data-custom-layout")
    expect(response.body).to include('class="blog__header"')
  end

  it "renders editorial previews with the active theme's templates, but not its JavaScript" do
    drafts = Fabricate(:private_category, group: Group[:staff])
    SiteSetting.blog_drafts_category = drafts.id
    private_topic = Fabricate(:topic, category: drafts, user: admin)
    private_post = Fabricate(:post, topic: private_topic, user: admin)
    theme =
      create_blog_theme(
        attributes.stringify_keys.merge(
          "template_article" => "<div data-custom-article>{{ article.body_html }}</div>",
          "template_layout" => "<div data-custom-layout>{{ content_html }}</div>",
          "javascript" => "window.blogOnly = true;",
        ),
        user: admin,
      )
    activate_blog_theme(theme, user: admin)
    get "https://test.localhost/session/#{admin.encoded_username}/become"
    get "https://test.localhost/blog-editor/preview/#{private_topic.id}"
    expect(response.status).to eq(200)
    html = Nokogiri.HTML5(response.body)
    expect(html.at_css("[data-custom-layout] [data-custom-article]").inner_html).to include(
      private_post.cooked,
    )
    expect(html.at_css("script[data-blog-custom-script]")).to be_nil

    get "https://test.localhost/blog-editor/preview/#{private_topic.id}",
        params: {
          blog_safe_mode: 1,
        }
    expect(response.body).to include(private_post.cooked)
    expect(response.body).not_to include("data-custom-layout", "data-custom-article")

    get "https://blog.example.com/feed.xml"
    expect(response.status).to eq(200)
    expect(Nokogiri.XML(response.body).at_xpath("/rss/channel")).to be_present
  end

  it "exposes only public frozen articles to a custom listing template" do
    publication =
      Blog::Publication.create!(
        topic: topic,
        discussion_topic: topic,
        published: true,
        published_at: 1.day.ago,
        path: "/public-story",
      )
    private_category = Fabricate(:private_category, group: Group[:staff])
    private_topic =
      Fabricate(
        :topic,
        category: private_category,
        user: admin,
        title: "Private draft title not for readers",
      )
    Fabricate(:post, topic: private_topic, user: admin)
    theme =
      create_blog_theme(
        attributes.stringify_keys.merge(
          "template_index" =>
            "{% for article in articles %}<h2>{{ article.title }}</h2>{{ article.raw }}{{ article.source_topic_id }}{% endfor %}",
        ),
        user: admin,
      )
    activate_blog_theme(theme, user: admin)
    get "https://blog.example.com/"
    expect(response.status).to eq(200)
    expect(response.body).to include(publication.published_revision.title)
    expect(response.body).not_to include(private_topic.title, first_post.raw)
  end

  # `block` is the theme's root BEM block.
  shared_examples "a bundled theme" do |id, block|
    let(:reference_theme) { Blog::ThemePresets.find(id) }

    it "previews each page with the local identity and preserves the discussion and live theme" do
      publication =
        Blog::Publication.create!(
          topic: topic,
          discussion_topic: topic,
          published: true,
          published_at: 1.day.ago,
          path: "/reference-story",
        )
      Blog::Path.create!(publication: publication, path: publication.path)
      active = Blog::BlogTheme.active_for(Blog::Instance.default_blog)
      token = Blog::ThemePreview.token_for(reference_theme, blog: Blog::Instance.default_blog)

      {
        "/" => 200,
        "/archive" => 200,
        publication.path => 200,
        "/about" => 200,
        "/missing-reference-page" => 404,
      }.each do |path, status|
        get "https://blog.example.com#{path}", params: { blog_theme_preview: token }
        expect(response.status).to eq(status)
        document = Nokogiri.HTML5(response.body)
        expect(document.css(".#{block} #main").size).to eq(1)
        expect(document.at_css(".#{block}__brand").text).to include(
          Blog::Instance.default_blog.name,
        )
        expect(document.css("[data-template-diagnostic]")).to be_empty
        if path == publication.path
          expect(document.css("#discussion").size).to eq(1)
          expect(document.at_css(".blog-article__body").inner_html).to include(first_post.cooked)
        end
      end
      expect(Blog::BlogTheme.active_for(Blog::Instance.default_blog)).to eq(active)
    end

    it "renders an empty listing and carries the preview through archive searches" do
      token = Blog::ThemePreview.token_for(reference_theme, blog: Blog::Instance.default_blog)
      get "https://blog.example.com/archive",
          params: {
            blog_theme_preview: token,
            q: "No matching article",
          }

      expect(response.status).to eq(200)
      document = Nokogiri.HTML5(response.body)
      expect(document.at_css(".#{block}__empty").text).to include(I18n.t("blog.empty_title"))
      expect(document.at_css('input[name="blog_theme_preview"]')["value"]).to eq(token)
      expect(document.at_css('input[name="q"]')["value"]).to eq("No matching article")
      expect(document.css("[data-template-diagnostic]")).to be_empty
    end
  end

  describe "Discourse Blog preset" do
    it_behaves_like "a bundled theme", "discourse-blog", "discourse-journal"

    it "swaps the listing's archive link for a menu of the blog's tags" do
      blog = Blog::Instance.default_blog
      token = Blog::ThemePreview.token_for(Blog::ThemePresets.find("discourse-blog"), blog:)
      toolbar = -> do
        get "https://blog.example.com/", params: { blog_theme_preview: token }
        Nokogiri.HTML5(response.body).at_css(".discourse-journal__toolbar")
      end
      expect(toolbar.call.at_css("> a").text).to include(I18n.t("blog.all_articles"))

      topic.tags << Fabricate(:tag, name: "field-notes")
      publication =
        Blog::Publication.create!(
          topic:,
          discussion_topic: topic,
          published: true,
          published_at: 1.day.ago,
          path: "/reference-story",
        )
      Blog::Path.create!(publication:, path: publication.path)

      menu = toolbar.call.at_css("details")
      expect(menu.at_css("summary").text).to eq(I18n.t("blog.tags"))
      expect(menu.css("a").map(&:text)).to eq(["field-notes"])
    end

    context "with several articles" do
      include_context "with a public blog"

      it "shows more of the blog's articles below an article" do
        article, other = Array.new(2) { publish_blog_article }
        blog = Blog::Instance.default_blog
        token = Blog::ThemePreview.token_for(Blog::ThemePresets.find("discourse-blog"), blog:)

        get article.url, params: { blog_theme_preview: token }

        band = Nokogiri.HTML5(response.body).at_css(".discourse-journal__related")
        expect(band.css("h2 a").map(&:text)).to eq([other.article.title])
      end
    end
  end

  describe "Broadsheet preset" do
    it_behaves_like "a bundled theme", "broadsheet", "broadsheet"
  end

  describe "presets" do
    let(:preset) { Blog::ThemePresets.find("discourse-blog") }

    before { get "https://test.localhost/session/#{admin.encoded_username}/become" }

    it "lists presets before drafts and marks the built-in design active" do
      draft = create_blog_theme(attributes, user: admin)

      get "https://test.localhost/admin/plugins/blog/themes.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["themes"].map { |theme| theme["id"] }).to eq(
        ["default", "broadsheet", "discourse-blog", draft["id"]],
      )
      expect(response.parsed_body["active"]["id"]).to eq("default")
    end

    it "serves an activated preset from the shipped files and can switch back to the default" do
      post "https://test.localhost/admin/plugins/blog/themes/discourse-blog/activate.json",
           params: {
             revision: 1,
           }
      expect(response.status).to eq(200)

      get "https://blog.example.com/blog-theme.css"
      expect(response.body).to include("--blog-accent-color: #795ee8;", preset["css"])

      post "https://test.localhost/admin/plugins/blog/themes/default/activate.json",
           params: {
             revision: 1,
           }
      expect(response.status).to eq(200)

      get "https://blog.example.com/blog-theme.css"
      expect(response.body).not_to include(preset["css"])
      expect(Blog::BlogTheme.active_for(Blog::Instance.default_blog)["id"]).to eq("default")
    end

    it "falls back to the default when an active preset is no longer shipped" do
      PluginStore.set(Blog::BlogTheme::STORE, "active", { "id" => "retired", "preset" => true })

      expect(Blog::BlogTheme.active_for(Blog::Instance.default_blog)["id"]).to eq("default")
    end

    it "does not edit or delete presets" do
      put "https://test.localhost/admin/plugins/blog/themes/discourse-blog.json",
          params: {
            theme: attributes,
            revision: 1,
          }
      expect(response.status).to eq(404)

      delete "https://test.localhost/admin/plugins/blog/themes/discourse-blog.json",
             params: {
               revision: 1,
             }
      expect(response.status).to eq(404)
    end
  end

  describe "management" do
    # parity: plugin-blog.access.anonymous
    # parity: plugin-blog.access.themes
    it "requires administrators and rejects the public blog origin" do
      get "https://test.localhost/admin/plugins/blog/themes.json"
      expect(response.status).to eq(403)
      get "https://test.localhost/session/#{moderator.encoded_username}/become"
      get "https://test.localhost/admin/plugins/blog/themes.json"
      expect(response.status).to eq(403)
      post "https://test.localhost/admin/plugins/blog/themes.json", params: { theme: attributes }
      expect(response.status).to eq(403)
      expect(Blog::BlogTheme.all).to be_empty
      get "https://test.localhost/session/#{admin.encoded_username}/become"
      get "https://test.localhost/admin/plugins/blog/themes.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["themes"]).to all(include("preset" => true))
      get "https://blog.example.com/admin/plugins/blog/themes.json"
      expect(response.status).to eq(404)
    end

    it "serves focused theme data and supports direct loading of all admin pages" do
      get "https://test.localhost/session/#{admin.encoded_username}/become"
      post "https://test.localhost/admin/plugins/blog/themes.json", params: { theme: attributes }
      draft = response.parsed_body
      get "https://test.localhost/admin/plugins/blog/themes/#{draft["id"]}.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("theme", "id")).to eq(draft["id"])
      expect(response.parsed_body.dig("theme", "css")).to eq(attributes[:css])
      expect(response.parsed_body.dig("theme", "preview_url")).to be_present
      %W[
        themes
        themes/new
        themes/import/new
        themes/#{draft["id"]}/edit
        identity
        appearance
      ].each do |path|
        get "https://test.localhost/admin/plugins/blog/#{path}"
        expect(response.status).to eq(200)
      end
      get "https://test.localhost/admin/plugins/blog/themes/missing.json"
      expect(response.status).to eq(404)
      get "https://test.localhost/session/#{moderator.encoded_username}/become"
      get "https://test.localhost/admin/plugins/blog/themes/#{draft["id"]}.json"
      expect(response.status).to eq(403)
    end

    it "previews a theme on the blog the list is shown for" do
      engineering =
        Blog::Instance.create!(name: "Engineering", slug: "engineering", published: false)
      get "https://test.localhost/session/#{admin.encoded_username}/become"

      get "https://test.localhost/admin/plugins/blog/themes.json",
          params: {
            blog_id: engineering.id,
          }
      preview_url = response.parsed_body["themes"].first["preview_url"]

      expect(preview_url).to start_with(
        "#{Discourse.base_url}/blog/engineering/?blog_theme_preview=",
      )
      get preview_url
      expect(response.status).to eq(200)
      expect(response.body).to include("Engineering")
    end

    it "saves multiple drafts without changing readers, then explicitly activates a snapshot" do
      get "https://test.localhost/session/#{admin.encoded_username}/become"
      post "https://test.localhost/admin/plugins/blog/themes.json", params: { theme: attributes }
      expect(response.status).to eq(201)
      draft = response.parsed_body
      expect(draft["preview_url"]).to start_with("https://blog.example.com/?blog_theme_preview=")
      get "https://blog.example.com/blog-theme.css"
      expect(response.body).not_to include(attributes[:css])
      get "https://blog.example.com/"
      expect(Nokogiri.HTML5(response.body).at_css('link[href*="blog-theme.css"]')).to be_present

      post "https://test.localhost/admin/plugins/blog/themes/#{draft["id"]}/activate.json",
           params: {
             revision: draft["revision"],
           }
      expect(response.status).to eq(200)
      get "https://blog.example.com/"
      html = Nokogiri.HTML5(response.body)
      css_url = html.at_css('link[href*="blog-theme.css"]')["href"]
      js_url = html.at_css("script[data-blog-custom-script]")["src"]

      changed =
        attributes.merge(css: ".blog { font-size: 42px; }", javascript: "window.changed = true;")
      put "https://test.localhost/admin/plugins/blog/themes/#{draft["id"]}.json",
          params: {
            theme: changed,
            revision: 1,
          }
      expect(response.status).to eq(200)
      expect(response.parsed_body["revision"]).to eq(2)
      get "https://blog.example.com/blog-theme.css"
      expect(response.body).to include(attributes[:css])
      expect(response.body).not_to include(changed[:css])

      post "https://test.localhost/admin/plugins/blog/themes/#{draft["id"]}/activate.json",
           params: {
             revision: 2,
           }
      get "https://blog.example.com/blog-theme.css"
      expect(response.body).to include(changed[:css])
      get css_url
      expect(response.body).to include(attributes[:css])
      get js_url
      expect(response.body).to eq(attributes[:javascript])
      expect(
        UserHistory.where(acting_user_id: admin.id, custom_type: "blog_theme_activate").count,
      ).to eq(2)

      post "https://test.localhost/admin/plugins/blog/themes.json",
           params: {
             theme: attributes.merge(name: "Another design"),
           }
      expect(response.status).to eq(201)
      get "https://test.localhost/admin/plugins/blog/themes.json"
      expect(
        response.parsed_body["themes"]
          .reject { |theme| theme["preset"] }
          .map { |theme| theme["name"] },
      ).to contain_exactly("Quiet draft", "Another design")
      expect(response.parsed_body["active"]["revision"]).to eq(2)
    end

    it "rejects stale changes and activation, and protects the active theme from deletion" do
      get "https://test.localhost/session/#{admin.encoded_username}/become"
      post "https://test.localhost/admin/plugins/blog/themes.json", params: { theme: attributes }
      draft = response.parsed_body
      put "https://test.localhost/admin/plugins/blog/themes/#{draft["id"]}.json",
          params: {
            theme: attributes.merge(name: "Updated"),
            revision: 1,
          }
      put "https://test.localhost/admin/plugins/blog/themes/#{draft["id"]}.json",
          params: {
            theme: attributes,
            revision: 1,
          }
      expect(response.status).to eq(400)
      post "https://test.localhost/admin/plugins/blog/themes/#{draft["id"]}/activate.json",
           params: {
             revision: 1,
           }
      expect(response.status).to eq(400)
      delete "https://test.localhost/admin/plugins/blog/themes/#{draft["id"]}.json",
             params: {
               revision: 1,
             }
      expect(response.status).to eq(400)
      post "https://test.localhost/admin/plugins/blog/themes/#{draft["id"]}/activate.json",
           params: {
             revision: 2,
           }
      expect(response.status).to eq(200)
      delete "https://test.localhost/admin/plugins/blog/themes/#{draft["id"]}.json",
             params: {
               revision: 2,
             }
      expect(response.status).to eq(400)
      expect(Blog::BlogTheme.find(draft["id"])["name"]).to eq("Updated")
    end

    # parity: plugin-blog.themes.delete
    it "validates bounded theme content and permits deleting unused drafts" do
      get "https://test.localhost/session/#{admin.encoded_username}/become"
      [
        { name: "" },
        { accent_color: "red; }" },
        { css: "a" * 65_537 },
        { javascript: "ü" * 32_769 },
      ].each do |invalid|
        post "https://test.localhost/admin/plugins/blog/themes.json",
             params: {
               theme: attributes.merge(invalid),
             }
        expect(response.status).to eq(400)
      end
      expect(Blog::BlogTheme.all).to be_empty
      post "https://test.localhost/admin/plugins/blog/themes.json", params: { theme: attributes }
      draft = response.parsed_body
      delete "https://test.localhost/admin/plugins/blog/themes/#{draft["id"]}.json",
             params: {
               revision: 1,
             }
      expect(response.status).to eq(204)
      get draft["preview_url"]
      expect(response.status).to eq(404)
    end
  end

  describe "when the site may not use custom themes" do
    let!(:in_use) do
      theme = create_blog_theme(attributes.stringify_keys, user: admin)
      activate_blog_theme(theme, user: admin)
      theme
    end
    let!(:spare) do
      create_blog_theme(attributes.merge(name: "Spare draft").stringify_keys, user: admin)
    end
    let(:refusal) { [I18n.t("blog.themes.custom_unavailable")] }

    before do
      SiteSetting.blog_custom_themes_enabled = false
      get "https://test.localhost/session/#{admin.encoded_username}/become"
    end

    it "refuses every way of making or changing a theme" do
      requests = {
        "/themes.json" => {
          theme: attributes,
        },
        "/themes/import.json" => {
          repository: "https://github.com/example/theme",
        },
        "/themes/#{spare["id"]}/pull.json" => {
          revision: spare["revision"],
        },
        "/themes/#{spare["id"]}/activate.json" => {
          revision: spare["revision"],
        },
        "/theme-authoring/preview.json" => {
          theme: attributes,
          page: "index",
        },
      }
      requests.each do |path, params|
        post "https://test.localhost/admin/plugins/blog#{path}", params: params
        expect(response.status).to eq(403), path
        expect(response.parsed_body["errors"]).to eq(refusal), path
      end

      put "https://test.localhost/admin/plugins/blog/themes/#{spare["id"]}.json",
          params: {
            theme: attributes.merge(css: ".blog { color: red; }"),
            revision: spare["revision"],
          }
      expect(response.status).to eq(403)

      get "https://test.localhost/admin/plugins/blog/themes/#{spare["id"]}/export"
      Tempfile.create(%w[blog-theme .zip]) do |file|
        file.binmode
        file.write(response.body)
        file.flush
        post "https://test.localhost/admin/plugins/blog/themes/import.json",
             params: {
               file: Rack::Test::UploadedFile.new(file.path, "application/zip"),
             }
      end
      expect(response.status).to eq(403)
      expect(Blog::BlogTheme.all.map { _1["id"] }).to contain_exactly(in_use["id"], spare["id"])
    end

    it "keeps the theme in use, the built-in designs, and exporting and deleting" do
      expect(Blog::BlogTheme.active_for(Blog::Instance.default_blog)["id"]).to eq(in_use["id"])

      get "https://test.localhost/admin/plugins/blog/themes/#{spare["id"]}/export"
      expect(response.status).to eq(200)

      delete "https://test.localhost/admin/plugins/blog/themes/#{spare["id"]}.json",
             params: {
               revision: spare["revision"],
             }
      expect(response.status).to eq(204)

      post "https://test.localhost/admin/plugins/blog/themes/#{Blog::ThemePresets::DEFAULT_ID}/activate.json",
           params: {
             revision: 1,
           }
      expect(response.status).to eq(200)
      expect(Blog::BlogTheme.active_for(Blog::Instance.default_blog)["id"]).to eq(
        Blog::ThemePresets::DEFAULT_ID,
      )
    end
  end

  describe "ZIP endpoints" do
    it "exports the saved draft and imports the download as a new inactive draft" do
      get "https://test.localhost/session/#{admin.encoded_username}/become"
      theme = create_blog_theme(attributes.stringify_keys, user: admin)

      get "https://test.localhost/admin/plugins/blog/themes/#{theme["id"]}/export"

      expect(response.status).to eq(200)
      expect(response.media_type).to eq("application/zip")
      expect(response.headers["Content-Disposition"]).to include(
        "attachment",
        "blog-theme-quiet-draft.zip",
      )
      Tempfile.create(%w[blog-theme .zip]) do |file|
        file.binmode
        file.write(response.body)
        file.flush
        post "https://test.localhost/admin/plugins/blog/themes/import.json",
             params: {
               file: Rack::Test::UploadedFile.new(file.path, "application/zip"),
             }
      end

      expect(response.status).to eq(201)
      expect(response.parsed_body["name"]).to eq(theme["name"])
      expect(response.parsed_body["id"]).not_to eq(theme["id"])
      expect(response.parsed_body["source"]).to be_nil
      expect(Blog::BlogTheme.active_for(Blog::Instance.default_blog)["id"]).to eq(
        Blog::ThemePresets::DEFAULT_ID,
      )
    end

    it "imports a theme's fonts and images and serves them to its stylesheet and templates" do
      get "https://test.localhost/session/#{admin.encoded_username}/become"
      files = {
        "blog-theme.json" =>
          attributes
            .slice(:name, :accent_color, :paper_color, :ink_color)
            .merge(version: 2)
            .to_json,
        "blog.css" => '@font-face { font-family: Body; src: url("assets/fonts/body.woff2"); }',
        "templates/layout.liquid" => '<img src="{{ assets["logo.png"] }}">{{ content_html }}',
        "assets/fonts/body.woff2" => "font bytes",
        "assets/logo.png" => "image bytes",
      }
      archive =
        Zip::OutputStream.write_buffer do |zip|
          files.each do |name, content|
            zip.put_next_entry(name)
            zip.write(content)
          end
        end

      Tempfile.create(%w[blog-theme .zip]) do |file|
        file.binmode
        file.write(archive.string)
        file.flush
        post "https://test.localhost/admin/plugins/blog/themes/import.json",
             params: {
               file: Rack::Test::UploadedFile.new(file.path, "application/zip"),
             }
      end

      expect(response.status).to eq(201)
      theme = response.parsed_body
      expect(theme["assets"]).to eq(%w[fonts/body.woff2 logo.png])
      urls = Blog::ThemeAssets.urls(Blog::BlogTheme.find(theme["id"]))

      post "https://test.localhost/admin/plugins/blog/themes/#{theme["id"]}/activate.json",
           params: {
             revision: theme["revision"],
           }
      get "https://blog.example.com/"
      html = Nokogiri.HTML5(response.body)
      expect(html.at_css("img")["src"]).to eq(urls["logo.png"])
      get html.at_css('link[href*="blog-theme.css"]')["href"]
      expect(response.body).to include(%(src: url("#{urls["fonts/body.woff2"]}")))

      get "https://test.localhost/admin/plugins/blog/themes/#{theme["id"]}/export"
      Zip::File.open_buffer(response.body) do |zip|
        expect(zip.read("assets/fonts/body.woff2")).to eq("font bytes".b)
        expect(zip.read("assets/logo.png")).to eq("image bytes".b)
      end
    end

    # parity: plugin-blog.access.themes-zip
    it "restricts imports and exports to admins on the discussion host" do
      theme = create_blog_theme(attributes.stringify_keys, user: admin)
      get "https://test.localhost/admin/plugins/blog/themes/#{theme["id"]}/export"
      expect(response.status).to eq(403)
      post "https://test.localhost/admin/plugins/blog/themes/import.json",
           params: {
             file: "theme.zip",
           }
      expect(response.status).to eq(403)

      get "https://test.localhost/session/#{moderator.encoded_username}/become"
      get "https://test.localhost/admin/plugins/blog/themes/#{theme["id"]}/export"
      expect(response.status).to eq(403)
      post "https://test.localhost/admin/plugins/blog/themes/import.json",
           params: {
             file: "theme.zip",
           }
      expect(response.status).to eq(403)

      get "https://test.localhost/session/#{admin.encoded_username}/become"
      get "https://blog.example.com/admin/plugins/blog/themes/#{theme["id"]}/export"
      expect(response.status).to eq(404)
      get "https://test.localhost/admin/plugins/blog/themes/missing/export"
      expect(response.status).to eq(404)
      post "https://test.localhost/admin/plugins/blog/themes/import.json",
           params: {
             file: "theme.zip",
           }
      expect(response.status).to eq(400)
    end
  end

  describe "Git endpoints" do
    it "imports and pulls the configured source without activating it" do
      Dir.mktmpdir do |directory|
        File.write(
          File.join(directory, "blog-theme.json"),
          attributes.except(:css, :javascript).merge(version: 1).to_json,
        )
        File.write(File.join(directory, "blog.css"), attributes[:css])
        importer = ThemeStore::DirectoryImporter.new(directory)
        importer.stubs(:version).returns("a" * 40)
        Blog::ThemeImporter::GitSource.stubs(:new).returns(importer)
        get "https://test.localhost/session/#{admin.encoded_username}/become"
        post "https://test.localhost/admin/plugins/blog/themes/import.json",
             params: {
               repository: "https://github.com/example/theme",
               branch: "design",
             }
        expect(response.status).to eq(201)
        draft = response.parsed_body
        expect(draft.dig("source", "branch")).to eq("design")
        File.write(File.join(directory, "blog.css"), ".blog { color: blue; }")
        post "https://test.localhost/admin/plugins/blog/themes/#{draft["id"]}/pull.json",
             params: {
               revision: 1,
             }
        expect(response.status).to eq(200)
        expect(response.parsed_body["revision"]).to eq(2)
        expect(response.parsed_body["css"]).to eq(".blog { color: blue; }")
        get "https://blog.example.com/blog-theme.css"
        expect(response.body).not_to include(attributes[:css], ".blog { color: blue; }")
        expect(File.exist?(importer.temp_folder)).to eq(false)
      end
    end

    it "renders Git failures as errors rather than raising inside the hijacked request" do
      theme = create_blog_theme(attributes, user: admin)
      get "https://test.localhost/session/#{admin.encoded_username}/become"

      post "https://test.localhost/admin/plugins/blog/themes/import.json",
           params: {
             repository: "http://example.com/theme",
           }
      expect(response.status).to eq(400)
      expect(response.parsed_body["errors"]).to eq([I18n.t("blog.themes.repository_invalid")])

      post "https://test.localhost/admin/plugins/blog/themes/#{theme["id"]}/pull.json",
           params: {
             revision: 1,
           }
      expect(response.status).to eq(400)

      post "https://test.localhost/admin/plugins/blog/themes/missing/pull.json",
           params: {
             revision: 1,
           }
      expect(response.status).to eq(404)
    end

    it "rejects disallowed repositories and themes that fail validation" do
      Dir.mktmpdir do |directory|
        File.write(
          File.join(directory, "blog-theme.json"),
          attributes.merge(accent_color: "red", version: 1).to_json,
        )
        importer = ThemeStore::DirectoryImporter.new(directory)
        importer.stubs(:version).returns("a" * 40)
        Blog::ThemeImporter::GitSource.stubs(:new).returns(importer)
        get "https://test.localhost/session/#{admin.encoded_username}/become"

        post "https://test.localhost/admin/plugins/blog/themes/import.json",
             params: {
               repository: "https://github.com/example/theme",
             }
        expect(response.status).to eq(400)
        expect(response.parsed_body["errors"]).to eq([I18n.t("blog.themes.invalid")])

        GlobalSetting.stubs(:allowed_theme_repos).returns("https://github.com/example/other")
        post "https://test.localhost/admin/plugins/blog/themes/import.json",
             params: {
               repository: "https://github.com/example/theme",
             }
        expect(response.status).to eq(403)
      end
      expect(Blog::BlogTheme.all).to be_empty
    end
  end

  describe "preview" do
    it "previews only public content and carries the capability through navigation and assets" do
      publication =
        Blog::Publication.create!(
          topic: topic,
          path: "/a-story",
          published: true,
          published_at: 1.day.ago,
        )
      publication.paths.create!(path: publication.path)
      get "https://test.localhost/session/#{admin.encoded_username}/become"
      post "https://test.localhost/admin/plugins/blog/themes.json", params: { theme: attributes }
      draft = response.parsed_body
      get draft["preview_url"]
      expect(response.status).to eq(200)
      expect(response.headers["Cache-Control"]).to include("no-store")
      expect(response.headers["X-Robots-Tag"]).to include("noindex")
      expect(response.headers["Referrer-Policy"]).to eq("no-referrer")
      html = Nokogiri.HTML5(response.body)
      expect(html.at_css("body")["data-blog-theme"]).to be_nil
      expect(html.at_css('link[href$="/editorial.css"]')).to be_nil
      expect(html.at_css(".blog__preview").text).to include(attributes[:name])
      expect(html.at_css('link[rel="canonical"]')).to be_nil
      expect(html.at_css(".blog-card h2 a")["href"]).to include(
        "#{publication.path}?blog_theme_preview=",
      )
      expect(html.at_css(".blog__nav a")["href"]).to include("blog_theme_preview=")
      get html.at_css('link[href*="blog-theme.css"]')["href"]
      expect(response.body).to include(attributes[:css], "#112233")
      get html.at_css("script[data-blog-custom-script]")["src"]
      expect(response.body).to eq(attributes[:javascript])
      get "https://blog.example.com/blog-custom.js"
      expect(response.body).not_to include(attributes[:javascript])
      get "https://test.localhost/blog-custom.js",
          params: {
            blog_theme_preview:
              URI.decode_www_form(URI(draft["preview_url"]).query).to_h["blog_theme_preview"],
          }
      expect(response.status).to eq(404)
      get "#{draft["preview_url"]}&blog_safe_mode=1"
      expect(Nokogiri.HTML5(response.body).at_css("script[data-blog-custom-script]")).to be_nil

      get html.at_css(".blog-card h2 a")["href"]
      expect(response.status).to eq(200)
      get html.at_css(".blog__nav a")["href"]
      expect(
        Nokogiri.HTML5(response.body).at_css('input[name="blog_theme_preview"]')["value"],
      ).to be_present

      topic.update!(category: Fabricate(:private_category, group: Group[:staff]))
      get html.at_css(".blog-card h2 a")["href"]
      expect(response.status).to eq(404)
    end

    it "rejects tampered, expired, and superseded preview links" do
      get "https://test.localhost/session/#{admin.encoded_username}/become"
      post "https://test.localhost/admin/plugins/blog/themes.json", params: { theme: attributes }
      draft = response.parsed_body
      get "#{draft["preview_url"]}tampered"
      expect(response.status).to eq(404)
      freeze_time 61.minutes.from_now
      get draft["preview_url"]
      expect(response.status).to eq(404)
      get "https://test.localhost/admin/plugins/blog/themes.json"
      url =
        response.parsed_body["themes"].find { |theme| theme["id"] == draft["id"] }["preview_url"]
      get url
      expect(response.status).to eq(200)
      put "https://test.localhost/admin/plugins/blog/themes/#{draft["id"]}.json",
          params: {
            theme: attributes,
            revision: 1,
          }
      get url
      expect(response.status).to eq(404)
    end
  end
end
