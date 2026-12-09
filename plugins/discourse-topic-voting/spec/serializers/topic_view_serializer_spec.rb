# frozen_string_literal: true

describe TopicViewSerializer do
  let(:user) { Fabricate(:user) }
  let(:category) { Fabricate(:category) }
  let(:topic) { Fabricate(:topic, category_id: category.id) }
  let(:topic_view) { TopicView.new(topic, user) }
  let(:guardian) { Guardian.new(user) }

  describe "can_vote" do
    it "returns nil when voting disabled" do
      SiteSetting.topic_voting_enabled = false
      DiscourseTopicVoting::CategorySetting.create!(category: category)

      json = TopicViewSerializer.new(topic_view, scope: guardian, root: false).as_json

      expect(json[:can_vote]).to eq(nil)
    end

    it "returns false when topic not in category" do
      SiteSetting.topic_voting_enabled = true

      json = TopicViewSerializer.new(topic_view, scope: guardian, root: false).as_json

      expect(json[:can_vote]).to eq(false)
    end

    it "returns false when voting disabled and topic not in category" do
      json = TopicViewSerializer.new(topic_view, scope: guardian, root: false).as_json

      expect(json[:can_vote]).to eq(false)
    end

    it "returns true when voting enabled and topic in category" do
      SiteSetting.topic_voting_enabled = true
      DiscourseTopicVoting::CategorySetting.create!(category: category)

      json = TopicViewSerializer.new(topic_view, scope: guardian, root: false).as_json

      expect(json[:can_vote]).to eq(true)
    end
  end

  describe "vote_count" do
    it "omits vote_count and skips querying when voting is not enabled on the category" do
      SiteSetting.topic_voting_enabled = true
      Fabricate(:topic_voting_vote_count, topic: topic, votes_count: 3)

      queries =
        track_sql_queries do
          json = TopicViewSerializer.new(topic_view, scope: guardian, root: false).as_json
          expect(json).not_to have_key(:vote_count)
          expect(json).not_to have_key(:user_voted)
        end

      expect(queries.any? { |q| q.include?("topic_voting_") }).to eq(false)
    end

    it "returns the topic vote counts when voting is enabled on the category" do
      SiteSetting.topic_voting_enabled = true
      DiscourseTopicVoting::CategorySetting.create!(category: category)
      Fabricate(:topic_voting_vote_count, topic: topic, votes_count: 3)

      json = TopicViewSerializer.new(topic_view, scope: guardian, root: false).as_json

      expect(json[:vote_count]).to eq(3)
    end
  end

  describe "user_voted" do
    before do
      SiteSetting.topic_voting_enabled = true
      DiscourseTopicVoting::CategorySetting.create!(category: category)
    end

    it "returns true if the user has voted on the topic" do
      json = TopicViewSerializer.new(topic_view, scope: guardian, root: false).as_json

      expect(json[:user_voted]).to eq(false)

      Fabricate(:topic_voting_votes, topic: topic, user: user)
      json = TopicViewSerializer.new(topic_view, scope: guardian, root: false).as_json

      expect(json[:user_voted]).to eq(true)
    end
  end
end
