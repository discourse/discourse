# frozen_string_literal: true

RSpec.describe "tasks/search" do
  describe "search:reindex" do
    fab!(:topic)
    fab!(:first_post) { Fabricate(:post, topic: topic) }
    fab!(:reply) { Fabricate(:post, topic: topic) }

    before { SearchIndexer.enable }

    it "indexes the latest content of posts edited while it is running" do
      edited = false
      allow(SearchIndexer).to receive(:index).and_wrap_original do |original, record, **options|
        if record == topic && !edited
          edited = true
          reply.update!(cooked: "<p>edited content</p>")
        end
        original.call(record, **options)
      end

      capture_stdout { invoke_rake_task("search:reindex") }

      expect(edited).to eq(true)
      expect(reply.post_search_data.reload.raw_data).to eq("edited content")
    end

    it "does not leave the posts it indexed queued for another reindex" do
      capture_stdout { invoke_rake_task("search:reindex") }

      expect([first_post, reply].map { |post| post.reload.post_search_data.version }).to all(
        eq(SearchIndexer::POST_INDEX_VERSION),
      )
    end
  end
end
