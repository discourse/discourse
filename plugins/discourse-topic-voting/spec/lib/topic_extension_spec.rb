# frozen_string_literal: true

describe DiscourseTopicVoting::TopicExtension do
  let(:user) { Fabricate(:user) }
  let(:user2) { Fabricate(:user) }

  let(:topic) { Fabricate(:topic) }
  let(:topic2) { Fabricate(:topic) }

  before do
    SiteSetting.topic_voting_enabled = true
    SiteSetting.topic_voting_show_who_voted = true
  end

  describe "#update_vote_count" do
    it "upserts topic votes count" do
      topic.update_vote_count
      topic2.update_vote_count

      expect(topic.reload.topic_vote_count.votes_count).to eq(0)
      expect(topic2.reload.topic_vote_count.votes_count).to eq(0)

      DiscourseTopicVoting::Vote.create!(user: user, topic: topic)
      topic.update_vote_count
      topic2.update_vote_count

      expect(topic.reload.topic_vote_count.votes_count).to eq(1)
      expect(topic2.reload.topic_vote_count.votes_count).to eq(0)

      DiscourseTopicVoting::Vote.create!(user: user2, topic: topic)
      DiscourseTopicVoting::Vote.create!(user: user, topic: topic2)
      topic.update_vote_count
      topic2.update_vote_count

      expect(topic.reload.topic_vote_count.votes_count).to eq(2)
      expect(topic2.reload.topic_vote_count.votes_count).to eq(1)
    end
  end

  describe "#who_voted" do
    it "returns the most recent voters up to the limit" do
      DiscourseTopicVoting::Vote.create!(user:, topic:, created_at: 2.hours.ago)
      DiscourseTopicVoting::Vote.create!(user: user2, topic:, created_at: 1.hour.ago)

      expect(topic.who_voted(limit: 1)).to eq([user2])
    end

    it "includes voters whose votes were archived (e.g. closed topics)" do
      archived_user = Fabricate(:user)
      DiscourseTopicVoting::Vote.create!(user: archived_user, topic:, archive: true)

      expect(topic.who_voted(limit: 10)).to eq([archived_user])
    end
  end

  describe "#user_voted?" do
    it "checks vote existence without loading all votes into memory" do
      DiscourseTopicVoting::Vote.create!(user: user2, topic:)
      user
      fresh_topic = Topic.find(topic.id)

      queries = track_sql_queries { expect(fresh_topic.user_voted?(user)).to eq(false) }

      expect(fresh_topic.association(:votes)).not_to be_loaded
      expect(queries.length).to eq(1)
      expect(queries.first).to include("LIMIT 1")

      DiscourseTopicVoting::Vote.create!(user:, topic:)
      expect(fresh_topic.user_voted?(user)).to eq(true)
    end

    it "reuses preloaded votes without querying" do
      DiscourseTopicVoting::Vote.create!(user:, topic:)
      user2
      preloaded_topic = Topic.includes(:votes).find(topic.id)

      queries =
        track_sql_queries do
          expect(preloaded_topic.user_voted?(user)).to eq(true)
          expect(preloaded_topic.user_voted?(user2)).to eq(false)
        end

      expect(queries).to be_empty
    end
  end

  describe "topic associations" do
    it "keeps soft-deleted topics available from votes and vote counts" do
      vote = DiscourseTopicVoting::Vote.create!(user: user, topic: topic)
      topic_vote_count = DiscourseTopicVoting::TopicVoteCount.create!(topic: topic, votes_count: 1)

      topic.trash!

      expect(vote.reload.topic).to eq(topic)
      expect(topic_vote_count.reload.topic).to eq(topic)
    end
  end
end
