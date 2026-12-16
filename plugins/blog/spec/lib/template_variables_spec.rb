# frozen_string_literal: true

RSpec.describe Blog::TemplateVariables do
  include_context "with a public blog"

  fab!(:tag) { Fabricate(:tag, name: "field-notes") }
  fab!(:publication) { publish_blog_article(path: "/field-story") }

  describe "#to_h" do
    it "describes the site and an unfiltered listing" do
      update_default_blog(about: "We publish **field notes**.")

      variables = described_class.new(title: "Home", publications: [publication]).to_h

      expect(variables["site"]).to include(
        "title" => Blog::Instance.default_blog.name,
        "url" => "https://blog.example.com/",
        "archive_url" => "https://blog.example.com/archive",
        "feed_url" => "https://blog.example.com/feed.xml",
        "editor_url" => "#{Discourse.base_url}/blog-editor",
      )
      expect(variables["site"]["about_html"]).to include("<strong>field notes</strong>")
      expect(variables["page"]).to include(
        "title" => "Home",
        "heading" => Blog::Instance.default_blog.name,
        "eyebrow" => I18n.t("blog.from_the_blog"),
        "archive" => false,
        "previous_url" => nil,
        "next_url" => nil,
      )
      expect(variables["labels"]).to include("archive" => I18n.t("blog.archive"))
      expect(variables["articles"].map { |article| article["url"] }).to eq([publication.url])
      expect(variables["article"]).to be_nil
      expect(variables["related_articles"]).to eq([])
    end

    it "lists the tags of the blog's public articles, by name" do
      hidden = Fabricate(:tag, name: "staff-only")
      Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden.name])
      unused = Fabricate(:tag, name: "unused")
      early = Fabricate(:tag, name: "announcements")
      publish_blog_article(Fabricate(:topic, category: blog_category, tags: [tag, early, hidden]))

      site = described_class.new.to_h["site"]

      expect(site["tags"]).to eq(
        [
          { "name" => "announcements", "url" => "https://blog.example.com/tag/announcements" },
          { "name" => "field-notes", "url" => "https://blog.example.com/tag/field-notes" },
        ],
      )
      expect(site["tags"].pluck("name")).not_to include(unused.name)
    end

    it "looks the listing's tags up once" do
      other = publish_blog_article(Fabricate(:topic, category: blog_category, tags: [tag]))
      variables = described_class.new(publications: [publication, other])

      queries = track_sql_queries { variables.to_h }

      expect(variables.to_h["articles"].map { |article| article["tags"].map { _1["name"] } }).to eq(
        [[], [tag.name]],
      )
      # One lookup for every card, and one for the site's own tag list.
      expect(queries.count { |sql| sql.include?('FROM "tags"') }).to eq(2)
    end

    it "links neighbouring archive pages, keeping the search and theme preview" do
      variables =
        described_class.new(
          path: "/archive",
          archive: true,
          page: 2,
          more: true,
          query: "needle",
          preview_token: "preview-token",
        ).to_h

      expect(variables["page"]).to include(
        "heading" => I18n.t("blog.archive"),
        "archive" => true,
        "query" => "needle",
        "preview_token" => "preview-token",
        "previous_url" =>
          "https://blog.example.com/archive?page=1&q=needle&blog_theme_preview=preview-token",
        "next_url" =>
          "https://blog.example.com/archive?page=3&q=needle&blog_theme_preview=preview-token",
      )
      expect(variables["site"]["url"]).to eq(
        "https://blog.example.com/?blog_theme_preview=preview-token",
      )
    end

    it "names the tag on tag pages" do
      expect(described_class.new(tag:).to_h["page"]).to include(
        "heading" => tag.name,
        "eyebrow" => I18n.t("blog.tagged", tag: tag.name),
      )
    end

    it "describes the page with the blog description" do
      update_default_blog(description: "Notes & stories")

      variables = described_class.new(tag:)

      expect(variables.description).to eq("Notes & stories")
      expect(variables.to_h["page"]).to include(
        "description" => "Notes & stories",
        "description_html" => "<p>Notes &amp; stories</p>",
      )
    end

    it "describes tag pages with the tag's description" do
      tag.update!(description: "Dispatches from [the field](/c/field).")

      variables = described_class.new(tag:)

      expect(variables.description).to eq("Dispatches from the field.")
      expect(variables.to_h["page"]["description_html"]).to include(
        "<a href=\"#{Discourse.base_url}/c/field\">the field</a>",
      )
    end

    it "leaves the description out when the blog has none" do
      update_default_blog(description: "")

      expect(described_class.new.to_h["page"]["description_html"]).to be_nil
    end

    it "includes the full article on article pages" do
      article = Blog::ArticleVariables.new(publication)

      expect(described_class.new(article:).to_h["article"]).to include(
        "url" => publication.url,
        "body_html" => be_present,
      )
    end

    it "lists the articles related to an article as cards" do
      other =
        publish_blog_article(
          Fabricate(:topic, category: blog_category, tags: [tag]),
          path: "/other",
        )
      article = Blog::ArticleVariables.new(publication)

      related = described_class.new(article:, related: -> { [other] }).to_h["related_articles"]

      expect(related).to contain_exactly(
        include(
          "title" => other.article.title,
          "url" => other.url,
          "tags" => [
            { "name" => "field-notes", "url" => "https://blog.example.com/tag/field-notes" },
          ],
        ),
      )
    end
  end

  describe "#assigns" do
    fab!(:other) { publish_blog_article(path: "/other") }

    let(:related) { Blog::Publication.where(id: other.id) }
    let(:assigns) do
      described_class.new(
        article: Blog::ArticleVariables.new(publication),
        related: -> { related },
      ).assigns
    end

    def render_layout(source)
      Blog::TemplateRenderer.render("layout", assigns, theme: { "template_layout" => source })
    end

    it "leaves related articles unloaded for a template that doesn't show them" do
      render_layout("{{ article.title }}")

      expect(related).not_to be_loaded
    end

    it "loads related articles for a template that shows them" do
      expect(render_layout("{{ related_articles.first.title }}")).to eq(other.article.title)
    end
  end
end
