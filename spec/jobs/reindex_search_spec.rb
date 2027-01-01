# frozen_string_literal: true

RSpec.describe Jobs::ReindexSearch do
  subject(:job) { described_class.new }

  let(:locale) { "fr" }

  before do
    SearchIndexer.enable
    Jobs.run_immediately!
  end

  # This works since test db has a small record less than limit.
  # Didn't check `topic` because topic doesn't have posts in fabrication
  # thus no search data
  shared_examples "rebuilding search data after a locale change" do |record_type:|
    it "rebuilds `#{record_type}` when default_locale changes" do
      SiteSetting.default_locale = "en"
      model = Fabricate(record_type.to_sym)
      SiteSetting.default_locale = locale
      job.execute({})
      expect(model.public_send("#{record_type}_search_data").locale).to eq locale
    end

    it "rebuilds `#{record_type}` when INDEX_VERSION changes" do
      model = Fabricate(record_type.to_sym)
      # so that search data can be reindexed
      search_data = model.public_send("#{record_type}_search_data")
      search_data.update!(version: 0)
      model.reload

      job.execute({})
      expect(model.public_send("#{record_type}_search_data").version).to eq(
        "SearchIndexer::#{record_type.upcase}_INDEX_VERSION".constantize,
      )
    end
  end

  context "when reindexing posts" do
    include_examples "rebuilding search data after a locale change", record_type: "post"
  end

  context "when reindexing categories" do
    include_examples "rebuilding search data after a locale change", record_type: "category"
  end

  context "when reindexing users" do
    include_examples "rebuilding search data after a locale change", record_type: "user"
  end

  describe "rebuild_posts" do
    class FakeIndexer
      def self.index(post, force:)
        get_posts.push(post)
      end

      def self.posts
        get_posts
      end

      def self.reset
        get_posts.clear
      end

      private

      def self.get_posts
        @posts ||= []
      end
    end

    after { FakeIndexer.reset }

    it "does not reindex trashed posts or posts in deleted topics" do
      post = Fabricate(:post)
      post2 = Fabricate(:post)
      post3 = Fabricate(:post)
      PostSearchData.delete_all
      post2.topic.trash!
      post3.trash!

      job.rebuild_posts(indexer: FakeIndexer)

      expect(FakeIndexer.posts).to contain_exactly(post)
    end

    it "does not reindex posts with a development version" do
      Fabricate(:post, version: SearchIndexer::POST_INDEX_VERSION + 1)

      job.rebuild_posts(indexer: FakeIndexer)

      expect(FakeIndexer.posts).to eq([])
    end

    it "does not reindex posts with empty raw content" do
      post = Fabricate(:post)
      post.post_search_data.destroy!

      post2 = Fabricate.build(:post, raw: "", post_type: Post.types[:small_action])

      post2.save!(validate: false)

      job.rebuild_posts(indexer: FakeIndexer)

      expect(FakeIndexer.posts).to contain_exactly(post)
    end

    it "indexes the latest content of posts edited while the job is running" do
      posts = Fabricate.times(2, :post)
      PostSearchData.update_all(version: SearchIndexer::REINDEX_VERSION)

      edited_post = nil
      allow(SearchIndexer).to receive(:index).and_wrap_original do |original, record, **options|
        if edited_post.nil?
          edited_post = posts.find { |post| post != record }
          edited_post.update!(cooked: "<p>edited content</p>")
        end
        original.call(record, **options)
      end

      job.rebuild_posts

      expect(edited_post.post_search_data.reload.raw_data).to eq("edited content")
    end
  end

  describe "rebuild_registered_search_handlers" do
    let(:plugin) { Plugin::Instance.new }
    let(:mock_model_class) do
      Class.new do
        def self.name
          "TestModel"
        end

        def self.table_name
          "test_models"
        end

        def self.find_by(id:)
          return nil unless id == 1
          new(id: id)
        end

        def initialize(id:)
          @id = id
        end

        attr_reader :id
      end
    end

    let(:mock_search_data_class) { double }

    after { DiscoursePluginRegistry.reset! }

    it "rebuilds records for registered search handlers" do
      indexer = mock("SearchIndexer")
      indexer.expects(:index).once

      plugin.register_search_index(
        model_class: mock_model_class,
        search_data_class: mock_search_data_class,
        index_version: 1,
        search_data: ->(record, indexer_helper) { { a_weight: "test" } },
        load_unindexed_record_ids: ->(**_args) { [1] },
      )

      job.rebuild_registered_search_handlers(indexer: indexer)
    end

    it "skips disabled handlers" do
      indexer = mock("SearchIndexer")
      indexer.expects(:index).never

      plugin.register_search_index(
        model_class: mock_model_class,
        search_data_class: mock_search_data_class,
        index_version: 1,
        search_data: ->(record, indexer_helper) { { a_weight: "test" } },
        load_unindexed_record_ids: ->(**_args) { [1] },
        enabled: -> { false },
      )

      job.rebuild_registered_search_handlers(indexer: indexer)
    end

    it "passes limit and index_version to load_unindexed_record_ids" do
      indexer = mock("SearchIndexer")
      received_args = nil

      plugin.register_search_index(
        model_class: mock_model_class,
        search_data_class: mock_search_data_class,
        index_version: 2,
        search_data: ->(record, indexer_helper) { { a_weight: "test" } },
        load_unindexed_record_ids:
          lambda do |**args|
            received_args = args
            []
          end,
      )

      job.rebuild_registered_search_handlers(limit: 5000, indexer: indexer)

      expect(received_args[:limit]).to eq(5000)
      expect(received_args[:index_version]).to eq(2)
    end

    it "handles missing records gracefully" do
      indexer = mock("SearchIndexer")
      indexer.expects(:index).never

      plugin.register_search_index(
        model_class: mock_model_class,
        search_data_class: mock_search_data_class,
        index_version: 1,
        search_data: ->(record, indexer_helper) { { a_weight: "test" } },
        load_unindexed_record_ids: ->(**_args) { [999] },
      )

      expect { job.rebuild_registered_search_handlers(indexer: indexer) }.not_to raise_error
    end

    it "uses the handler scope to load records when provided" do
      indexer = mock("SearchIndexer")
      scoped_record = stub(id: 42)
      custom_scope = mock("custom_scope")
      custom_scope.expects(:find_by).with(id: 42).returns(scoped_record)
      indexer.expects(:index).with(scoped_record, force: true).once

      plugin.register_search_index(
        model_class: mock_model_class,
        scope: -> { custom_scope },
        search_data_class: mock_search_data_class,
        index_version: 1,
        search_data: ->(record, indexer_helper) { { a_weight: "test" } },
        load_unindexed_record_ids: ->(**_args) { [42] },
      )

      job.rebuild_registered_search_handlers(indexer: indexer)
    end
  end

  describe "#execute" do
    it "removes topic search data for trashed topics" do
      topic = Fabricate(:post).topic
      topic2 = Fabricate(:post).topic

      [topic, topic2].each { |t| SearchIndexer.index(t, force: true) }

      freeze_time(1.day.ago) { topic.trash! }

      expect { job.execute({}) }.to change { TopicSearchData.count }.by(-1)
      expect(Topic.pluck(:id)).to contain_exactly(topic2.id)

      expect(TopicSearchData.pluck(:topic_id)).to contain_exactly(topic2.topic_search_data.topic_id)
    end

    it "removes post search data for empty posts and trashed topics" do
      post = Fabricate(:post)
      post2 = Fabricate(:post, post_type: Post.types[:small_action])
      post2.raw = ""
      post2.save!(validate: false)
      post3 = Fabricate(:post)
      post3.topic.trash!
      post4, post5, post6 = nil

      freeze_time(1.day.ago) do
        post4 = Fabricate(:post)
        post4.topic.trash!

        post5 = Fabricate(:post)
        post6 = Fabricate(:post, topic_id: post5.topic_id)
        post6.trash!
      end

      expect { job.execute({}) }.to change { PostSearchData.count }.by(-3)

      expect(Post.pluck(:id)).to contain_exactly(post.id, post2.id, post3.id, post4.id, post5.id)

      expect(PostSearchData.pluck(:post_id)).to contain_exactly(post.id, post3.id, post5.id)
    end
  end
end
