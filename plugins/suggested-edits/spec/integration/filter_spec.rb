# frozen_string_literal: true

RSpec.describe "Suggested edits filters" do
  fab!(:review_group, :group)
  fab!(:reviewer) { Fabricate(:user, groups: [review_group]) }

  before do
    SiteSetting.suggested_edits_enabled = true
    SiteSetting.suggested_edits_review_groups = review_group.id.to_s
  end

  describe "TopicsFilter with:suggested-edits" do
    fab!(:topic_with_pending, :topic)
    fab!(:topic_without, :topic)
    fab!(:topic_with_dismissed, :topic)

    fab!(:post_with_pending) { Fabricate(:post, topic: topic_with_pending, post_number: 1) }
    fab!(:post_without) { Fabricate(:post, topic: topic_without, post_number: 1) }
    fab!(:post_with_dismissed) { Fabricate(:post, topic: topic_with_dismissed, post_number: 1) }

    fab!(:pending_edit) { Fabricate(:suggested_edit, post: post_with_pending, status: 0) }
    fab!(:dismissed_edit) { Fabricate(:suggested_edit, post: post_with_dismissed, status: 2) }

    def filtered_topic_ids(guardian)
      TopicsFilter
        .new(guardian: guardian)
        .filter_from_query_string("with:suggested-edits")
        .pluck(:id)
    end

    it "returns only topics with pending suggested edits to reviewers" do
      expect(filtered_topic_ids(reviewer.guardian)).to contain_exactly(topic_with_pending.id)
    end

    it "returns only their own topics to post authors" do
      Fabricate(:suggested_edit, post: post_without)

      expect(filtered_topic_ids(post_with_pending.user.guardian)).to contain_exactly(
        topic_with_pending.id,
      )
    end

    it "returns nothing to users who cannot review" do
      expect(filtered_topic_ids(Fabricate(:user).guardian)).to be_empty
      expect(filtered_topic_ids(Guardian.new)).to be_empty
    end

    it "has no effect when the plugin is disabled" do
      SiteSetting.suggested_edits_enabled = false

      expect(filtered_topic_ids(post_with_pending.user.guardian)).to contain_exactly(
        topic_with_pending.id,
        topic_without.id,
        topic_with_dismissed.id,
      )
    end
  end

  describe "topics_filter_options modifier" do
    it "adds the with:suggested-edits option for reviewers" do
      options = TopicsFilter.option_info(reviewer.guardian)
      option = options.find { |o| o[:name] == "with:suggested-edits" }

      expect(option).to be_present
      expect(option).to include(
        name: "with:suggested-edits",
        description: I18n.t("discourse_suggested_edits.filter.description"),
        type: "text",
      )
    end

    it "does not add the option for users who cannot review" do
      names = TopicsFilter.option_info(Fabricate(:user).guardian).map { |option| option[:name] }

      expect(names).not_to include("with:suggested-edits")
    end

    it "does not add the option when the plugin is disabled" do
      SiteSetting.suggested_edits_enabled = false

      options = TopicsFilter.option_info(reviewer.guardian)
      option = options.find { |o| o[:name] == "with:suggested-edits" }

      expect(option).to be_nil
    end
  end

  describe "search advanced filter" do
    before { SearchIndexer.enable }

    after { SearchIndexer.disable }

    it "returns topics with pending suggested edits only to reviewers" do
      topic_pending =
        Fabricate(:topic, title: "A topic with pending suggested edits for search testing")
      topic_none =
        Fabricate(:topic, title: "A topic without any suggested edits for search testing")
      post_pending = Fabricate(:post, topic: topic_pending)
      Fabricate(:post, topic: topic_none)
      Fabricate(:suggested_edit, post: post_pending, status: 0)

      SearchIndexer.index(topic_pending, force: true)
      SearchIndexer.index(topic_none, force: true)

      search = ->(guardian) do
        Search.execute("with:suggested-edits", guardian: guardian).posts.map(&:topic_id)
      end

      expect(search.call(reviewer.guardian)).to contain_exactly(topic_pending.id)
      expect(search.call(Guardian.new)).to be_empty
    end
  end
end
