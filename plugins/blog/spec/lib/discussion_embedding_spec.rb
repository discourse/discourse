# frozen_string_literal: true

RSpec.describe Blog::DiscussionEmbedding do
  fab!(:category)
  fab!(:engineering_category, :category)

  before { enable_blog!(category:, custom_domain: false) }

  def add_engineering_blog(url:)
    Blog::Instance
      .new(name: "Engineering", slug: "engineering", category: engineering_category, url:)
      .tap { |blog| blog.save!(validate: false) }
  end

  describe ".sync" do
    it "turns on the full app embed, without an embedding host, for a blog under the forum" do
      expect { described_class.sync }.to change { SiteSetting.embed_full_app }.to(true).and(
        not_change { EmbeddableHost.count },
      )
    end

    it "adds an embedding host that allows every path for each blog on its own domain" do
      update_default_blog(url: "https://blog.example.com")
      add_engineering_blog(url: "https://engineering.example.com:8443")

      2.times { described_class.sync }

      expect(EmbeddableHost.pluck(:host, :allowed_paths, :category_id)).to contain_exactly(
        ["blog.example.com", nil, category.id],
        ["engineering.example.com:8443", nil, engineering_category.id],
      )
    end

    it "removes only its own hosts once a blog stops needing them, and leaves the full app embed on" do
      update_default_blog(url: "https://blog.example.com")
      engineering = add_engineering_blog(url: "https://engineering.example.com")
      described_class.sync

      update_default_blog(url: "https://news.example.com")
      engineering.update_columns(show_discussion: false)
      described_class.sync

      expect(EmbeddableHost.pluck(:host)).to contain_exactly("news.example.com")

      update_default_blog(url: nil)
      described_class.sync

      expect(EmbeddableHost.count).to eq(0)
      expect(SiteSetting.embed_full_app).to eq(true)
    end

    it "uses an embedding host an admin already added, and never removes it" do
      admin_host = Fabricate(:embeddable_host, host: "blog.example.com", category:)
      update_default_blog(url: "https://blog.example.com")
      described_class.sync

      update_default_blog(show_discussion: false)
      described_class.sync

      expect(EmbeddableHost.all).to contain_exactly(admin_host)
    end

    it "waits for a blog on its own domain to have a category" do
      update_default_blog(url: "https://blog.example.com", category_id: nil)

      expect { described_class.sync }.not_to change { EmbeddableHost.count }
    end
  end

  describe ".embeddable?" do
    let(:blog) { Blog::Instance.find_by!(is_default: true) }

    it "needs the blog's toggle and the full app embed for a blog under the forum" do
      expect(described_class.embeddable?(blog)).to eq(false)

      SiteSetting.embed_full_app = true
      expect(described_class.embeddable?(blog)).to eq(true)

      blog.update_columns(show_discussion: false)
      expect(described_class.embeddable?(blog)).to eq(false)
    end

    it "also needs an allowed embedding host for a blog on its own domain" do
      SiteSetting.embed_full_app = true
      blog.update_columns(url: "https://blog.example.com")
      expect(described_class.embeddable?(blog)).to eq(false)

      limited = Fabricate(:embeddable_host, host: "blog.example.com", allowed_paths: "^/posts/")
      expect(described_class.embeddable?(blog)).to eq(false)

      limited.update!(allowed_paths: nil)
      expect(described_class.embeddable?(blog)).to eq(true)

      limited.destroy!
      SiteSetting.embed_any_origin = true
      expect(described_class.embeddable?(blog)).to eq(true)
    end
  end
end
