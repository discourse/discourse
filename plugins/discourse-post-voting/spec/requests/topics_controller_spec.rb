# frozen_string_literal: true

describe TopicsController do
  fab!(:user)
  fab!(:topic) { Fabricate(:topic, subtype: Topic::POST_VOTING_SUBTYPE) }
  fab!(:post) { create_post(topic: topic) }
  fab!(:comment) { Fabricate(:post_voting_comment, raw: "this is a comment!", post: post) }

  fab!(:answer) { create_post(topic: topic) }
  fab!(:answer_2) { create_post(topic: topic) }
  fab!(:answer_3) { create_post(topic: topic) }

  fab!(:vote) do
    PostVoting::VoteManager.vote(answer_2, user, direction: PostVotingVote.directions[:up])
  end

  fab!(:vote_2) do
    PostVoting::VoteManager.vote(answer, user, direction: PostVotingVote.directions[:down])
  end

  before { SiteSetting.post_voting_enabled = true }

  describe "#show" do
    it "orders posts by number of votes for a Post Voting topic" do
      get "/t/#{topic.id}.json"

      expect(response.status).to eq(200)

      payload = response.parsed_body

      expect(payload["post_stream"]["posts"].map { |p| p["id"] }).to eq(
        [post.id, answer_2.id, answer_3.id, answer.id],
      )
    end

    it "redirects an over-range page to the last valid page" do
      get "/t/#{topic.id}.json?page=2"

      expect(response).to redirect_to("/t/#{topic.slug}/#{topic.id}.json")
    end

    it "orders posts by date of creation when 'activity' filter is provided" do
      get "/t/#{topic.id}.json?filter=#{TopicView::ACTIVITY_FILTER}"

      expect(response.status).to eq(200)

      payload = response.parsed_body

      expect(payload["post_stream"]["posts"].map { |p| p["id"] }).to eq(
        [post.id, answer.id, answer_2.id, answer_3.id],
      )
    end

    it "includes post_voting comments in crawler view" do
      get "/t/#{topic.slug}/#{topic.id}", env: { "HTTP_USER_AGENT" => "Googlebot" }

      expect(response.status).to eq(200)
      expect(response.body).to match(
        %r{<span class="post-voting-comments__comment-cooked" itemprop="text"><p>this is a comment!</p></span>},
      )
      expect(response.body).to match(%r{<span class="post-voting-answer-count__value">3</span>})
    end

    it "excludes whispers and small actions from the answer summary" do
      whisper = Fabricate(:whisper, topic: topic)
      Fabricate(:small_action, topic: topic)

      get "/posts/#{whisper.id}.json"
      expect(response.status).to eq(404)

      get "/t/#{topic.id}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body).to include(
        "answer_count" => 3,
        "last_answer_post_number" => answer_3.post_number,
        "last_answered_at" => answer_3.created_at.as_json,
        "last_answerer" => include("id" => answer_3.user_id),
      )
    end

    it "excludes comments on whispers and small actions from the last comment time" do
      %i[whisper small_action].each do |post_type|
        hidden_post = Fabricate(post_type, topic: topic)
        Fabricate(:post_voting_comment, post: hidden_post, created_at: 1.minute.from_now)
      end

      get "/t/#{topic.id}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body["last_commented_on"]).to eq(comment.created_at.as_json)
    end
  end
end
