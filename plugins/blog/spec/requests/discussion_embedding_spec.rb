# frozen_string_literal: true

RSpec.describe "Blog discussion on articles", type: :request do
  fab!(:admin)
  fab!(:category)
  fab!(:drafts) { Fabricate(:private_category, group: Group[:staff]) }
  fab!(:topic) { Fabricate(:topic, category: drafts, user: admin) }
  fab!(:first_post) { Fabricate(:post, topic:, user: admin, raw: "An article with a discussion.") }

  def publish_article
    publication = Blog::Publication.for_topic(topic)
    update_blog_metadata(publication, admin, path: "/story")
    publish_blog_draft(publication, admin)
  end

  def discussion_section
    Nokogiri.HTML5(response.body).at_css("#discussion")
  end

  describe "GET an article of a blog under the forum" do
    before { enable_blog!(category:, drafts:, custom_domain: false) }

    it "shows the discussion once the first article is published" do
      publication = publish_article

      get publication.url

      expect(discussion_section.at_css("#discourse-comments")["data-topic-id"]).to eq(
        publication.discussion_topic_id.to_s,
      )
    end

    it "has no discussion section when the blog's toggle is off" do
      update_default_blog(show_discussion: false)
      publication = publish_article

      get publication.url

      expect(response.status).to eq(200)
      expect(discussion_section).to be_nil
      expect(SiteSetting.embed_full_app).to eq(false)
    end

    it "links to the discussion when the frame can no longer load" do
      publication = publish_article
      SiteSetting.embed_full_app = false

      get publication.url

      expect(discussion_section.at_css("#discourse-comments")).to be_nil
      expect(discussion_section.css("a").map { |link| link["href"] }).to include(
        publication.discussion_topic.url,
      )
    end
  end

  describe "GET an article of a blog on its own domain" do
    before { enable_blog!(category:, drafts:) }

    it "shows the discussion and lets the blog's domain frame the community" do
      publication = publish_article

      get publication.url
      expect(discussion_section.at_css("#discourse-comments")).to be_present

      get publication.discussion_topic.relative_url
      expect(response.headers["Content-Security-Policy"]).to match(
        %r{frame-ancestors[^;]* https://#{BlogSpecHelpers::BLOG_HOST}},
      )
    end
  end

  describe "GET /embed/comments" do
    before { enable_blog!(category:, drafts:) }

    it "does not import a page of the blog as a topic" do
      publication = publish_article
      stub_request(:any, /#{BlogSpecHelpers::BLOG_HOST}/).to_return(
        body: "<html><title>A page of the blog</title><body>#{"A long story. " * 30}</body></html>",
        headers: {
          "Content-Type" => "text/html",
        },
      )
      Jobs.run_immediately!

      expect { get "/embed/comments", params: { embed_url: publication.url } }.not_to change {
        Topic.count
      }
    end
  end

  describe "PUT /admin/plugins/blog/blogs/:id.json" do
    before do
      enable_blog!(category:, drafts:)
      sign_in(admin)
    end

    it "saves the toggle and takes the blog's embedding host away with it" do
      publish_article
      blog = Blog::Instance.default_blog

      put "/admin/plugins/blog/blogs/#{blog.id}.json", params: { blog: { show_discussion: false } }

      expect(response.status).to eq(200)
      expect(response.parsed_body["show_discussion"]).to eq(false)
      expect(EmbeddableHost.count).to eq(0)
    end
  end

  describe "DELETE /admin/plugins/blog/blogs/:id.json" do
    fab!(:engineering_category, :category)

    before do
      enable_blog!(category:, drafts:, custom_domain: false)
      sign_in(admin)
    end

    it "removes the deleted blog's embedding host" do
      engineering =
        Blog::Instance.new(
          name: "Engineering",
          slug: "engineering",
          category: engineering_category,
          url: "https://engineering.example.com",
        )
      engineering.save!(validate: false)
      Blog::DiscussionEmbedding.sync

      expect { delete "/admin/plugins/blog/blogs/#{engineering.id}.json" }.to change {
        EmbeddableHost.pluck(:host)
      }.from(["engineering.example.com"]).to([])
    end
  end
end
