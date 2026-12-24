# frozen_string_literal: true

RSpec.describe PostsController do
  let(:admin) { Fabricate(:admin) }

  describe "#create" do
    it "fails gracefully without a post body" do
      key = Fabricate(:api_key).key

      expect do
        post "/posts.json",
             params: {
               title: "this is test body",
             },
             headers: {
               HTTP_API_USERNAME: admin.username,
               HTTP_API_KEY: key,
             }
      end.not_to change { Topic.count }

      expect(response.status).to eq(422)
    end
  end

  describe "#update" do
    it "keeps restricted category hashtags raw in public wiki polls and preserves votes" do
      SiteSetting.poll_enabled = true
      member = Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true)
      public_category = Fabricate(:category)
      restricted_category = Fabricate(:private_category, group: Fabricate(:group))

      post = create_post(user: admin, category: public_category, raw: <<~MD)
        Intro text.

        [poll type=regular results=always]
        # Vote on ##{restricted_category.slug}
        * Option ##{restricted_category.slug}
        * Keep as is
        [/poll]
      MD
      post.update!(wiki: true)
      poll = post.polls.first

      expect(poll.title).not_to include(restricted_category.name)
      expect(poll.poll_options.first.html).not_to include(restricted_category.name)

      DiscoursePoll::Poll.vote(member, post.id, poll.name, [poll.poll_options.first.digest])

      sign_in(member)
      freeze_time (SiteSetting.poll_edit_window_mins + 2).minutes.from_now
      put "/posts/#{post.id}.json", params: { post: { raw: <<~MD } }
        Edited intro text.

        [poll type=regular results=always]
        # Vote on ##{restricted_category.slug}
        * Option ##{restricted_category.slug}
        * Keep as is
        [/poll]
      MD

      expect(response.status).to eq(200)
      expect(poll.reload.poll_votes.count).to eq(1)
      expect(poll.title).not_to include(restricted_category.name)
    end
  end

  describe "#show" do
    describe "topics" do
      fab!(:admin)
      fab!(:topic) { Fabricate(:topic, user: admin) }

      fab!(:post1) { Fabricate(:post, topic:, raw: "[poll]\n- A\n- B\n[/poll]") }
      fab!(:post2) { Fabricate(:post, topic:, raw: "[poll results=on_vote]\n- A\n- B\n[/poll]") }
      fab!(:post3) { Fabricate(:post, topic:, raw: "[poll results=on_vote]\n- A\n- B\n[/poll]") }
      fab!(:post4) { Fabricate(:post, topic:, raw: "[poll results=on_vote]\n- A\n- B\n[/poll]") }
      fab!(:post5) do
        Fabricate(:post, topic:, raw: "[poll public=true results=staff_only]\n- A\n- B\n[/poll]")
      end
      fab!(:post6) do
        Fabricate(:post, topic:, raw: "[poll public=true results=staff_only]\n- A\n- B\n[/poll]")
      end
      fab!(:post7) { Fabricate(:post, topic:, raw: "[poll public=true]\n- A\n- B\n[/poll]") }

      context "when not logged in" do
        it "does not create N+1 queries to load polls" do
          queries = track_sql_queries { get "/t/#{topic.id}.json" }

          expect(response.status).to eq(200)

          poll_queries = queries.filter { |q| q =~ /FROM "?poll/ }
          # Expected queries:
          #
          # - load all polls
          # - load all options
          # - count votes for each poll
          # - count votes for each option
          # - voters for poll in post7
          expect(poll_queries.size).to eq(5)
        end
      end

      context "when logged in" do
        before { sign_in(admin) }

        it "does not create N+1 queries to load polls" do
          queries = track_sql_queries { get "/t/#{topic.id}.json" }

          poll_queries = queries.filter { |q| q =~ /FROM "?poll/ }

          # Expected queries:
          #
          # - all queries listed for "when not logged in" (except it loads voters for polls in post5, post6 and post7)
          # - query to find out if the user has voted in each poll
          expect(poll_queries.size).to eq(6)
        end
      end
    end
  end
end
