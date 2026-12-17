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

    it "returns 422 rather than 500 when topic_id is a boolean JSON value" do
      user = Fabricate(:user, trust_level: TrustLevel[1])
      sign_in(user)

      post "/posts.json",
           params: { topic_id: true, raw: "Yes, that looks good to me." }.to_json,
           headers: {
             "CONTENT_TYPE" => "application/json",
           }

      expect(response.status).to eq(422)
    end

    it "canonicalizes padded poll bodies before NewPostManager handlers cook them" do
      user = Fabricate(:user, trust_level: TrustLevel[1])
      sign_in(user)

      cooked_lengths = []
      allow(PrettyText).to receive(:cook).and_wrap_original do |original, raw, *args, **kwargs|
        cooked_lengths << raw.to_s.length
        original.call(raw, *args, **kwargs)
      end

      padded_raw =
        "[poll]\n* only one\n* only one\n[/poll]\n" + ("\n" * 50_000) + ("\u0000" * 50_000)
      post "/posts.json", params: { title: "Padded poll topic title", raw: padded_raw }

      expect(response.status).to eq(422)
      expect(cooked_lengths).not_to be_empty
      expect(cooked_lengths.max).to be <= SiteSetting.max_post_length
    end

    it "creates a multiple choice poll when a list marker uses a nonbreaking space" do
      user = Fabricate(:user, trust_level: TrustLevel[1])
      sign_in(user)

      nbsp_poll = "[poll type=multiple min=1 max=3]\n* one\n* two\n*\u00A0three\n[/poll]"
      post "/posts.json", params: { title: "NBSP poll topic title", raw: nbsp_poll }

      expect(response.status).to eq(200)
      expect(Poll.last.poll_options.count).to eq(3)
    end

    it "creates a poll when skip_validations allows an oversized body" do
      topic = Fabricate(:topic)
      poll_raw = "[poll]\n* a\n* b\n[/poll]\n" + ("x" * SiteSetting.max_post_length)

      expect do
        result =
          NewPostManager.new(
            admin,
            raw: poll_raw,
            topic_id: topic.id,
            skip_validations: true,
          ).perform
        expect(result.errors).to be_blank
      end.to change { Post.count }.by(1).and change { Poll.count }.by(1)
    end
  end

  describe "#update" do
    let(:poll_raw) { "[poll]\n* option one\n* option two\n[/poll]" }

    it "rejects an oversized poll edit without cooking or removing the existing poll" do
      user = Fabricate(:user, trust_level: TrustLevel[1])
      post = PostCreator.create!(user, title: "Poll edit topic title", raw: poll_raw)
      poll = post.polls.first
      option = poll.poll_options.first
      PollVote.create!(poll: poll, poll_option: option, user: user)

      sign_in(user)
      allow(PrettyText).to receive(:cook).and_call_original

      oversized = "#{poll_raw}\n#{"a" * SiteSetting.max_post_length}"
      put "/posts/#{post.id}.json", params: { post: { raw: oversized } }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"].size).to eq(1)
      expect(response.parsed_body["errors"].first).to include(
        "Body is limited to #{SiteSetting.max_post_length} characters",
      )
      expect(PrettyText).not_to have_received(:cook)
      expect(Poll.where(post_id: post.id).count).to eq(1)
      expect(PollOption.where(poll_id: poll.id).count).to eq(2)
      expect(PollVote.where(poll_id: poll.id).count).to eq(1)
    end

    it "returns 422 without removing the existing poll on an oversized edit without poll markup" do
      user = Fabricate(:user, trust_level: TrustLevel[1])
      post = PostCreator.create!(user, title: "Poll edit without markup topic", raw: poll_raw)
      poll = post.polls.first
      option = poll.poll_options.first
      PollVote.create!(poll: poll, poll_option: option, user: user)

      sign_in(user)
      allow(PrettyText).to receive(:cook).and_call_original

      oversized = "The quick brown fox jumps over the lazy dog. " * 800
      put "/posts/#{post.id}.json", params: { post: { raw: oversized } }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"].size).to eq(1)
      expect(response.parsed_body["errors"].first).to include(
        "Body is limited to #{SiteSetting.max_post_length} characters",
      )
      expect(PrettyText).not_to have_received(:cook)
      expect(Poll.where(post_id: post.id).count).to eq(1)
      expect(PollOption.where(poll_id: poll.id).count).to eq(2)
      expect(PollVote.where(poll_id: poll.id).count).to eq(1)
    end

    it "returns 422 with a single error and without cooking when an oversized edit contains a NUL byte" do
      user = Fabricate(:user, trust_level: TrustLevel[1])
      post = PostCreator.create!(user, title: "Poll edit with NUL byte topic", raw: poll_raw)
      poll = post.polls.first

      sign_in(user)
      allow(PrettyText).to receive(:cook).and_call_original

      prefix = "#{poll_raw}\na\u0000"
      oversized = prefix + ("b" * (SiteSetting.max_post_length + 1 - prefix.length))
      put "/posts/#{post.id}.json", params: { post: { raw: oversized } }

      expect(response.status).to eq(422)
      expect(response.parsed_body["error_type"]).to be_nil
      expect(response.parsed_body["errors"]).to eq(
        [
          "Body is limited to #{SiteSetting.max_post_length} characters; you entered #{SiteSetting.max_post_length + 1}.",
        ],
      )
      expect(PrettyText).not_to have_received(:cook)
      expect(Poll.where(post_id: post.id).count).to eq(1)
      expect(PollOption.where(poll_id: poll.id).count).to eq(2)
    end

    it "preserves the poll when an admin edits an oversized static doc post" do
      post = PostCreator.create!(admin, title: "Guidelines with poll topic", raw: poll_raw)
      SiteSetting.guidelines_topic_id = post.topic_id
      poll = post.polls.first
      option = poll.poll_options.first
      PollVote.create!(poll: poll, poll_option: option, user: admin)

      sign_in(admin)
      oversized = "#{poll_raw}\n#{"a" * SiteSetting.max_post_length}"
      put "/posts/#{post.id}.json", params: { post: { raw: oversized } }

      expect(response.status).to eq(200)
      expect(Poll.where(post_id: post.id).count).to eq(1)
      expect(PollOption.where(poll_id: poll.id).count).to eq(2)
      expect(PollVote.where(poll_id: poll.id).count).to eq(1)
    end
  end
end
