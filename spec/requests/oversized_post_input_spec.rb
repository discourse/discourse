# frozen_string_literal: true

RSpec.describe "Oversized post input and reference expansion" do
  fab!(:user) { Fabricate(:user, trust_level: TrustLevel[0]) }
  fab!(:tl1_user) { Fabricate(:user, trust_level: TrustLevel[1]) }
  fab!(:admin)

  def valid_body_of_length(length)
    sentence = "The quick brown fox jumps over the lazy dog near the river bank. "
    body = (sentence * ((length / sentence.length) + 2))[0, length]
    body[-1] = "x" if body.end_with?(" ")
    body
  end

  describe "pre-cook length gates" do
    it "rejects an oversized body with media and poll markup without cooking" do
      SiteSetting.skip_review_media_groups = Group::AUTO_GROUPS[:admins].to_s
      sign_in(user)

      raw =
        "![image](upload://abcdefghijklmnopqrstuvwx.jpeg)\n[poll]\n* a\n* b\n[/poll]\n" +
          valid_body_of_length(SiteSetting.max_post_length)

      allow(PrettyText).to receive(:cook).and_call_original

      expect do
        post "/posts.json", params: { raw: raw, title: "Oversized body test topic" }
      end.not_to change { Post.count }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"].first).to include(
        "Body is limited to #{SiteSetting.max_post_length} characters",
      )
      expect(PrettyText).not_to have_received(:cook)
    end

    it "accepts a body at max_post_length with trailing whitespace and NUL padding, and rejects one character over without cooking" do
      sign_in(tl1_user)

      at_limit = valid_body_of_length(SiteSetting.max_post_length)
      padded_valid = "#{at_limit}\u0000\u0000   \n\t "

      expect do
        post "/posts.json", params: { raw: padded_valid, title: "At limit padded body topic" }
      end.to change { Post.count }.by(1)

      expect(response).to have_http_status(:ok)
      created_post = Post.find(response.parsed_body["id"])
      expect(created_post.raw).to eq(at_limit)

      one_over = valid_body_of_length(SiteSetting.max_post_length + 1) + "\u0000   \n"
      allow(PrettyText).to receive(:cook).and_call_original

      expect do
        post "/posts.json", params: { raw: one_over, title: "One over padded body topic" }
      end.not_to change { Post.count }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"].first).to include(
        "you entered #{SiteSetting.max_post_length + 1}",
      )
      expect(PrettyText).not_to have_received(:cook)
    end

    it "enqueues a padded at-limit body with canonical raw in the review queue" do
      SiteSetting.approve_post_count = 1
      sign_in(user)

      at_limit = valid_body_of_length(SiteSetting.max_post_length)
      padded = "#{at_limit}\u0000\u0000   \n\t "

      expect do
        post "/posts.json", params: { raw: padded, title: "Queued padded body topic" }
      end.to change { ReviewableQueuedPost.count }.by(1)

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body["action"]).to eq("enqueued")
      expect(ReviewableQueuedPost.last.payload["raw"]).to eq(at_limit)
    end

    it "allows an admin to reply with an oversized body to a static doc topic" do
      guidelines_topic = Fabricate(:topic)
      SiteSetting.guidelines_topic_id = guidelines_topic.id
      sign_in(admin)

      oversized = valid_body_of_length(SiteSetting.max_post_length + 100)

      expect do
        post "/posts.json", params: { raw: oversized, topic_id: guidelines_topic.id }
      end.to change { Post.count }.by(1)

      expect(response).to have_http_status(:ok)
    end

    it "rejects an oversized emoji title without rendering emojis" do
      sign_in(tl1_user)

      oversized_title =
        "#{valid_body_of_length(SiteSetting.max_topic_title_length)} :smile: :smile: :smile:"
      allow(PrettyText).to receive(:unescape_emoji).and_call_original

      expect do
        post "/posts.json", params: { raw: "Normal post body here", title: oversized_title }
      end.not_to change { Topic.count }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body["errors"].size).to eq(1)
      expect(response.parsed_body["errors"].first).to include("Title is too long")
      expect(PrettyText).not_to have_received(:unescape_emoji)
    end
  end

  describe "markdown reference expansion budget" do
    it "bounds stored and served HTML for repeated reference definitions" do
      sign_in(tl1_user)

      title = "x" * 15_900
      raw = %([a]: /u "#{title}"\n\n) + ("[a] " * 200)

      post "/posts.json", params: { raw: raw, title: "Reference expansion test topic" }
      expect(response).to have_http_status(:ok)

      created_post = Post.find(response.parsed_body["id"])
      expect(created_post.cooked.bytesize).to be < 200_000
      expect(created_post.cooked).to include('href="/u"')

      sign_out
      get "/t/#{created_post.topic_id}.json"
      expect(response).to have_http_status(:ok)

      served_post =
        response.parsed_body["post_stream"]["posts"].find { |item| item["id"] == created_post.id }
      expect(served_post["cooked"].bytesize).to be < 200_000
    end
  end
end
