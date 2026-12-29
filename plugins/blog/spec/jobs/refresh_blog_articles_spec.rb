# frozen_string_literal: true

RSpec.describe Jobs::RefreshBlogArticles do
  include_context "with blog editorial setup"

  fab!(:topic) { Fabricate(:topic, category: drafts, user: writer) }
  fab!(:first_post) { Fabricate(:post, topic:, user: writer) }

  let(:discussion_post) { publication.discussion_topic.first_post }

  before { publish_blog_draft(publication, acting_user) }

  describe "#execute" do
    it "copies a rebaked discussion post into its published article" do
      discussion_post.update_columns(cooked: "<p>Rebaked after a restore.</p>")

      expect { described_class.new.execute({}) }.to change {
        Discourse.redis.get(Blog::AnonymousResponses::GENERATION_KEY)
      }

      expect(publication.reload).to have_attributes(
        cooked: "<p>Rebaked after a restore.</p>",
        word_count: 4,
      )
    end

    it "keeps the approved HTML when the discussion post's text changed after approval" do
      discussion_post.update_columns(raw: "Not approved.", cooked: "<p>Not approved.</p>")

      expect { described_class.new.execute({}) }.not_to change { publication.reload.cooked }
    end
  end
end
