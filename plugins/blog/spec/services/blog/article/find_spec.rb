# frozen_string_literal: true

RSpec.describe Blog::Article::Find do
  describe described_class::Contract, type: :model do
    it { is_expected.to validate_presence_of(:blog_id) }
    it { is_expected.to validate_presence_of(:path) }
  end

  describe ".call" do
    subject(:result) { described_class.call(params:, **dependencies) }

    include_context "with a public blog"

    fab!(:publication) { publish_blog_article(path: "/current-story") }

    let(:params) { { blog_id: blog.id, path: } }
    let(:blog) { Blog::Instance.default_blog }
    let(:dependencies) { { guardian: Guardian.new } }
    let(:path) { publication.path }

    context "when contract is invalid" do
      let(:path) { "" }

      it { is_expected.to fail_a_contract }
    end

    context "when no article was ever published at the path" do
      let(:path) { "/unknown-story" }

      it { is_expected.to fail_to_find_a_model(:stored_path) }
    end

    context "when the path belongs to another blog" do
      let(:blog) { Blog::Instance.create!(name: "Engineering", slug: "engineering") }

      it { is_expected.to fail_to_find_a_model(:stored_path) }
    end

    context "when the article is no longer public" do
      before { publication.update!(published: false) }

      it { is_expected.to fail_to_find_a_model(:publication) }
    end

    context "when the article has since moved to another path" do
      let(:path) { "/earlier-story" }

      before { publication.paths.create!(path:) }

      it { is_expected.to fail_a_policy(:requested_path_is_current) }
    end

    context "when everything's ok" do
      it { is_expected.to run_successfully }

      it "finds the article" do
        expect(result.publication).to eq(publication)
      end
    end

    context "with other articles on the blog" do
      fab!(:tag) { Fabricate(:tag, name: "field-notes") }
      fab!(:hidden_tag) { Fabricate(:tag, name: "staff-only") }
      fab!(:tagged_article) do
        publish_blog_article(
          Fabricate(:topic, category: blog_category, tags: [tag, hidden_tag]),
          published_at: 30.days.ago,
        )
      end

      let(:path) { tagged_article.path }

      before { Fabricate(:tag_group, permissions: { "staff" => 1 }, tag_names: [hidden_tag.name]) }

      def publish_tagged(tags, published_at:, **attributes)
        publish_blog_article(
          Fabricate(:topic, category: blog_category, tags:),
          published_at:,
          **attributes,
        )
      end

      it "relates articles sharing a tag, newest first, then fills up with the latest others" do
        older_match = publish_tagged([tag], published_at: 9.days.ago)
        newer_match = publish_tagged([tag], published_at: 5.days.ago)
        publish_tagged([], published_at: 3.days.ago)

        expect(result.related_publications).to eq([newer_match, older_match, publication])
      end

      it "doesn't relate articles through a tag readers can't see" do
        publish_tagged([hidden_tag], published_at: 9.days.ago)
        recent = publish_tagged([], published_at: 3.days.ago)
        newer = publish_tagged([], published_at: 2.days.ago)

        expect(result.related_publications).to eq([publication, newer, recent])
      end

      it "leaves out pages, unpublished articles and other blogs' articles" do
        other_blog = Blog::Instance.create!(name: "Engineering", slug: "engineering")
        publish_tagged([tag], published_at: 2.days.ago, page: true)
        publish_tagged([tag], published_at: 2.days.ago, published: false)
        publish_tagged([tag], published_at: 2.days.ago).update_columns(blog_id: other_blog.id)

        expect(result.related_publications).to eq([publication])
      end

      it "relates nothing to a standalone page" do
        tagged_article.update!(page: true)

        expect(result.related_publications).to be_empty
      end
    end
  end
end
