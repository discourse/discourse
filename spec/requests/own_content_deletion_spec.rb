# frozen_string_literal: true

RSpec.describe "Immediate own-content deletion", type: :request do
  fab!(:author) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:ordinary_user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:trusted_peer) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:trusted_group, :group)
  fab!(:moderator)
  fab!(:admin)

  let(:topic) { create_post.topic }
  let(:reply) { create_post(topic: topic, user: author) }

  before do
    SiteSetting.delete_removed_posts_after = 24
    SiteSetting.edit_history_visible_to_public = true

    trusted_group.add(author)
    trusted_group.add(trusted_peer)

    SiteSetting.immediately_delete_own_posts_and_topics_allowed_groups = trusted_group.id.to_s
  end

  it "preserves delayed topic deletion when the per-minute deletion limit is zero" do
    SiteSetting.max_post_deletions_per_minute = 0
    SiteSetting.max_post_deletions_per_day = 100

    first_post = create_post(user: author)
    sign_in(author)
    RateLimiter.enable

    delete "/t/#{first_post.topic_id}.json"

    aggregate_failures do
      expect(response.status).to eq(200)
      expect(first_post.reload).not_to be_trashed
      expect(first_post).to be_user_deleted
      expect(first_post.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]).to be_nil
      expect(first_post.topic.reload).not_to be_trashed
    end
  end

  it "preserves delayed topic deletion when the daily deletion limit is zero" do
    SiteSetting.max_post_deletions_per_minute = 10
    SiteSetting.max_post_deletions_per_day = 0

    first_post = create_post(user: author)
    sign_in(author)
    RateLimiter.enable

    delete "/t/#{first_post.topic_id}.json"

    aggregate_failures do
      expect(response.status).to eq(200)
      expect(first_post.reload).not_to be_trashed
      expect(first_post).to be_user_deleted
      expect(first_post.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]).to be_nil
      expect(first_post.topic.reload).not_to be_trashed
    end
  end

  it "enforces the per-minute deletion limit during immediate topic withdrawal" do
    SiteSetting.max_post_deletions_per_minute = 2
    SiteSetting.max_post_deletions_per_day = 100

    first_posts = Array.new(3) { create_post(user: author) }

    sign_in(author)
    RateLimiter.enable

    first_posts
      .first(2)
      .each do |first_post|
        delete "/t/#{first_post.topic_id}.json"

        expect(response.status).to eq(200)
        expect(first_post.reload).to be_trashed
      end

    delete "/t/#{first_posts.last.topic_id}.json"

    expect(response.status).to eq(429)
    expect(first_posts.last.reload).not_to be_trashed
  end

  it "shares the daily deletion limit across topic, individual and bulk withdrawals" do
    SiteSetting.max_post_deletions_per_minute = 10
    SiteSetting.max_post_deletions_per_day = 2

    first_post = create_post(user: author)
    replies = Array.new(2) { create_post(topic: topic, user: author) }

    sign_in(author)
    RateLimiter.enable

    delete "/t/#{first_post.topic_id}.json"
    expect(response.status).to eq(200)
    expect(first_post.reload).to be_trashed

    delete "/posts/#{replies.first.id}.json"
    expect(response.status).to eq(200)
    expect(replies.first.reload).to be_trashed

    delete "/posts/destroy_many.json", params: { post_ids: [replies.last.id] }

    expect(response.status).to eq(429)
    expect(replies.last.reload).not_to be_trashed
  end

  it "allows bulk author withdrawal within the deletion limits" do
    SiteSetting.max_post_deletions_per_minute = 2
    SiteSetting.max_post_deletions_per_day = 10

    replies = Array.new(2) { create_post(topic: topic, user: author) }

    sign_in(author)
    RateLimiter.enable

    delete "/posts/destroy_many.json", params: { post_ids: replies.map(&:id) }

    expect(response.status).to eq(200)
    expect(replies.all? { |reply| reply.reload.trashed? }).to eq(true)
  end

  it "enforces the per-minute deletion limit during bulk author withdrawal" do
    SiteSetting.max_post_deletions_per_minute = 2
    SiteSetting.max_post_deletions_per_day = 100

    replies = Array.new(3) { create_post(topic: topic, user: author) }

    sign_in(author)
    RateLimiter.enable

    delete "/posts/destroy_many.json", params: { post_ids: replies.map(&:id) }

    expect(response.status).to eq(429)
    expect(replies.none? { |reply| reply.reload.trashed? }).to eq(true)
  end

  it "enforces the daily deletion limit across individual and bulk author withdrawals" do
    SiteSetting.max_post_deletions_per_minute = 10
    SiteSetting.max_post_deletions_per_day = 2

    replies = Array.new(3) { create_post(topic: topic, user: author) }

    sign_in(author)
    RateLimiter.enable

    delete "/posts/#{replies.first.id}.json"

    expect(response.status).to eq(200)
    expect(replies.first.reload).to be_trashed

    delete "/posts/destroy_many.json", params: { post_ids: replies.drop(1).map(&:id) }

    expect(response.status).to eq(429)
    expect(replies.drop(1).none? { |reply| reply.reload.trashed? }).to eq(true)
  end

  it "preserves both deletion quotas when an oversized bulk withdrawal exceeds the daily limit" do
    SiteSetting.max_post_deletions_per_minute = 3
    SiteSetting.max_post_deletions_per_day = 2

    replies = Array.new(3) { create_post(topic: topic, user: author) }

    sign_in(author)
    RateLimiter.enable

    minute_limiter = RateLimiter.new(author, "delete_post_per_min", 3, 1.minute)
    daily_limiter = RateLimiter.new(author, "delete_post_per_day", 2, 1.day)

    delete "/posts/destroy_many.json", params: { post_ids: replies.map(&:id) }

    expect(response.status).to eq(429)
    expect(replies.none? { |reply| reply.reload.trashed? }).to eq(true)

    aggregate_failures do
      expect(minute_limiter.remaining).to eq(3)
      expect(daily_limiter.remaining).to eq(2)

      delete "/posts/destroy_many.json", params: { post_ids: replies.first(2).map(&:id) }

      expect(response.status).to eq(200)
      expect(replies.first(2).all? { |reply| reply.reload.trashed? }).to eq(true)
      expect(replies.last.reload).not_to be_trashed
    end
  end

  it "preserves remaining deletion quotas when a bulk withdrawal exceeds the per-minute limit" do
    SiteSetting.max_post_deletions_per_minute = 2
    SiteSetting.max_post_deletions_per_day = 10

    replies = Array.new(3) { create_post(topic: topic, user: author) }

    sign_in(author)
    RateLimiter.enable

    minute_limiter = RateLimiter.new(author, "delete_post_per_min", 2, 1.minute)
    daily_limiter = RateLimiter.new(author, "delete_post_per_day", 10, 1.day)

    delete "/posts/#{replies.first.id}.json"
    expect(response.status).to eq(200)

    delete "/posts/destroy_many.json", params: { post_ids: replies.drop(1).map(&:id) }

    expect(response.status).to eq(429)
    expect(replies.drop(1).none? { |reply| reply.reload.trashed? }).to eq(true)

    aggregate_failures do
      expect(minute_limiter.remaining).to eq(1)
      expect(daily_limiter.remaining).to eq(9)

      delete "/posts/destroy_many.json", params: { post_ids: [replies.second.id] }

      expect(response.status).to eq(200)
      expect(replies.second.reload).to be_trashed
      expect(replies.last.reload).not_to be_trashed
    end
  end

  it "preserves reply notifications across immediate author withdrawal and recovery" do
    notification = Fabricate(:replied_notification, user: ordinary_user, post: reply)

    sign_in(ordinary_user)

    [true, nil].each do |recent|
      get "/notifications.json", params: { recent: recent }

      expect(response.status).to eq(200)
      expect(response.parsed_body["notifications"].map { |n| n["id"] }).to include(notification.id)
    end

    PostDestroyer.new(author, reply.reload).destroy

    expect(reply.reload).to be_trashed
    expect(Notification.exists?(notification.id)).to eq(true)

    [true, nil].each do |recent|
      get "/notifications.json", params: { recent: recent }

      expect(response.status).to eq(200)
      expect(response.parsed_body["notifications"].map { |n| n["id"] }).not_to include(
        notification.id,
      )
    end

    PostDestroyer.new(author, reply.reload).recover

    expect(reply.reload).not_to be_trashed

    [true, nil].each do |recent|
      get "/notifications.json", params: { recent: recent }

      expect(response.status).to eq(200)
      expect(response.parsed_body["notifications"].map { |n| n["id"] }).to include(notification.id)
    end
  end

  it "preserves high-priority notifications during withdrawal and consistency cleanup" do
    notification =
      Fabricate(:replied_notification, user: ordinary_user, post: reply, high_priority: true)

    PostDestroyer.new(author, reply.reload).destroy

    Notification.ensure_consistency!

    expect(Notification.exists?(notification.id)).to eq(true)

    PostDestroyer.new(author, reply.reload).recover

    expect(Notification.exists?(notification.id)).to eq(true)
  end

  it "continues to remove reply notifications during moderator deletion" do
    notification = Fabricate(:replied_notification, user: ordinary_user, post: reply)

    PostDestroyer.new(moderator, reply.reload).destroy

    expect(reply.reload).to be_trashed
    expect(Notification.exists?(notification.id)).to eq(false)
  end

  it "allows an author to retrieve their personally deleted reply" do
    PostDestroyer.new(author, reply).destroy

    sign_in(author)

    get "/posts/#{reply.id}.json"

    expect(response.status).to eq(200)
  end

  it "allows an author to recover their personally deleted reply through the API" do
    PostDestroyer.new(author, reply).destroy

    sign_in(author)

    put "/posts/#{reply.id}/recover.json"

    expect(response.status).to eq(200)
    expect(reply.reload).not_to be_trashed
  end

  it "includes an author's personally deleted reply in their own topic stream" do
    PostDestroyer.new(author, reply).destroy

    sign_in(author)

    get "/t/#{topic.id}.json"

    expect(response.status).to eq(200)
    expect(response.parsed_body.dig("post_stream", "stream")).to include(reply.id)
  end

  context "when an author's global deletion permission is revoked" do
    fab!(:global_deletion_group, :group)

    let(:first_post) { create_post(user: author) }
    let(:own_topic) { first_post.topic }

    before do
      global_deletion_group.add(author)
      SiteSetting.delete_all_posts_and_topics_allowed_groups = global_deletion_group.id.to_s

      create_post(topic: own_topic, user: ordinary_user)

      sign_in(author)

      expect(Guardian.new(author.reload).can_delete_all_posts_and_topics?).to eq(true)

      delete "/t/#{own_topic.id}.json"

      expect(response.status).to eq(200)
      expect(own_topic.reload).to be_trashed
      expect(first_post.reload).to be_trashed
      expect(first_post.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]).to be_nil

      global_deletion_group.remove(author)
      author.reload

      expect(Guardian.new(author).can_delete_all_posts_and_topics?).to eq(false)
      expect(Guardian.new(author).in_own_content_deletion_group?).to eq(true)
    end

    it "excludes moderation-deleted topics from author visibility scopes" do
      guardian = Guardian.new(author)

      aggregate_failures do
        expect(guardian.can_see_topic_ids(topic_ids: [own_topic.id])).not_to include(own_topic.id)
        expect(guardian.can_discover_topic_ids(topic_ids: [own_topic.id])).not_to include(
          own_topic.id,
        )
      end
    end

    it "does not expose a topic previously deleted using global moderation permission" do
      aggregate_failures do
        expect(Guardian.new(author).can_see_topic?(own_topic)).to be_falsey

        get "/t/#{own_topic.id}.json"

        expect(response.status).to eq(404)
      end
    end

    it "does not recover a topic previously deleted using global moderation permission" do
      aggregate_failures do
        expect(Guardian.new(author).can_recover_topic?(own_topic)).to be_falsey

        put "/t/#{own_topic.id}/recover.json"

        expect(response.status).to eq(403).or eq(404)
        expect(own_topic.reload).to be_trashed
      end
    end

    it "does not bypass topic recovery restrictions through the first post" do
      aggregate_failures do
        expect(Guardian.new(author).can_recover_post?(first_post)).to be_falsey

        put "/posts/#{first_post.id}/recover.json"

        expect(response.status).to eq(403).or eq(404)
        expect(own_topic.reload).to be_trashed
        expect(first_post.reload).to be_trashed
      end
    end
  end

  it "includes immediately withdrawn topics in their author's visibility scopes" do
    first_post = create_post(user: author)
    own_topic = first_post.topic

    PostDestroyer.new(author, first_post).destroy

    expect(own_topic.reload).to be_trashed
    expect(first_post.reload.custom_fields[PostDestroyer::IMMEDIATELY_WITHDRAWN]).to be_truthy

    author_guardian = Guardian.new(author)
    ordinary_guardian = Guardian.new(ordinary_user)

    expect(author_guardian.can_see_topic_ids(topic_ids: [own_topic.id])).to include(own_topic.id)
    expect(author_guardian.can_discover_topic_ids(topic_ids: [own_topic.id])).to include(
      own_topic.id,
    )

    expect(ordinary_guardian.can_see_topic_ids(topic_ids: [own_topic.id])).not_to include(
      own_topic.id,
    )
    expect(ordinary_guardian.can_discover_topic_ids(topic_ids: [own_topic.id])).not_to include(
      own_topic.id,
    )
  end

  it "allows an author to view and recover their personally deleted topic" do
    first_post = create_post(user: author)
    own_topic = first_post.topic

    PostDestroyer.new(author, first_post).destroy

    sign_in(author)

    get "/t/#{own_topic.id}.json"

    expect(response.status).to eq(200)

    put "/t/#{own_topic.id}/recover.json"

    expect(response.status).to eq(200)
    expect(own_topic.reload).not_to be_trashed
    expect(first_post.reload).not_to be_trashed
  end

  it "excludes deleted replies from ordinary users' topic streams" do
    PostDestroyer.new(author, reply).destroy

    sign_in(ordinary_user)

    get "/t/#{topic.id}.json"

    expect(response.status).to eq(200)
    expect(response.parsed_body.dig("post_stream", "stream")).not_to include(reply.id)

    get "/posts/#{reply.id}.json"

    expect(response.status).to eq(404)
  end

  it "does not expose deleted replies to anonymous users" do
    PostDestroyer.new(author, reply).destroy

    get "/posts/#{reply.id}.json"

    expect(response.status).to eq(404)
  end

  it "does not expose another author's deleted reply to members of the same trusted group" do
    PostDestroyer.new(author, reply).destroy

    sign_in(trusted_peer)

    get "/posts/#{reply.id}.json"

    expect(response.status).to eq(404)

    put "/posts/#{reply.id}/recover.json"

    expect(response.status).to eq(404)
    expect(reply.reload).to be_trashed
  end

  it "does not allow authors to retrieve or recover replies deleted by moderators" do
    PostDestroyer.new(moderator, reply).destroy

    sign_in(author)

    get "/posts/#{reply.id}.json"

    expect(response.status).to eq(404)

    put "/posts/#{reply.id}/recover.json"

    expect(response.status).to eq(404)
    expect(reply.reload).to be_trashed
  end

  context "when explicitly requesting topic stream posts" do
    before do
      PostDestroyer.new(author, reply).destroy
      reply.reload
    end

    it "includes an author's withdrawn reply when explicitly requested" do
      sign_in(author)

      get "/t/#{topic.id}/posts.json", params: { post_ids: [topic.first_post.id, reply.id] }

      expect(response.status).to eq(200)

      ids = response.parsed_body.dig("post_stream", "posts").map { |p| p["id"] }

      expect(ids).to include(reply.id)
    end

    it "excludes withdrawn replies from ordinary users' explicit requests" do
      sign_in(ordinary_user)

      get "/t/#{topic.id}/posts.json", params: { post_ids: [topic.first_post.id, reply.id] }

      expect(response.status).to eq(200)

      ids = response.parsed_body.dig("post_stream", "posts").map { |p| p["id"] }

      expect(ids).to include(topic.first_post.id)
      expect(ids).not_to include(reply.id)
    end

    it "does not allow trusted peers to bypass visibility using show_deleted" do
      sign_in(trusted_peer)

      get "/t/#{topic.id}/posts.json",
          params: {
            post_ids: [topic.first_post.id, reply.id],
            show_deleted: true,
          }

      expect(response.status).to eq(200)

      ids = response.parsed_body.dig("post_stream", "posts").map { |p| p["id"] }

      expect(ids).to include(topic.first_post.id)
      expect(ids).not_to include(reply.id)
    end

    it "excludes withdrawn replies from anonymous explicit requests" do
      get "/t/#{topic.id}/posts.json", params: { post_ids: [topic.first_post.id, reply.id] }

      expect(response.status).to eq(200)

      ids = response.parsed_body.dig("post_stream", "posts").map { |p| p["id"] }

      expect(ids).not_to include(reply.id)
    end
  end

  it "returns a recovery navigation flag when an eligible author deletes their topic" do
    first_post = create_post(user: author)

    sign_in(author)

    delete "/t/#{first_post.topic_id}.json"

    expect(response.status).to eq(200)
    expect(first_post.topic.reload).to be_trashed
    expect(response.parsed_body).to include("can_recover_own_deleted_topic" => true)
  end

  it "preserves the existing topic deletion response for ordinary authors" do
    first_post = create_post(user: ordinary_user)

    sign_in(ordinary_user)

    delete "/t/#{first_post.topic_id}.json"

    expect(response.status).to eq(200)
    expect(response.body).to be_blank
    expect(first_post.reload).not_to be_trashed
    expect(first_post.user_deleted).to be_truthy
  end

  it "returns an immediate withdrawal indicator when an eligible author deletes a reply" do
    sign_in(author)

    delete "/posts/#{reply.id}.json"

    expect(response.status).to eq(200)
    expect(response.parsed_body).to include("immediately_withdrawn" => true)
    expect(reply.reload).to be_trashed
  end

  it "preserves the existing reply deletion response for ordinary authors" do
    ordinary_reply = create_post(topic: topic, user: ordinary_user)

    sign_in(ordinary_user)

    delete "/posts/#{ordinary_reply.id}.json"

    expect(response.status).to eq(200)
    expect(response.body).to be_blank
    expect(ordinary_reply.reload).not_to be_trashed
    expect(ordinary_reply.user_deleted?).to eq(true)
  end

  it "immediately soft-deletes an eligible author's reply through the API" do
    original_raw = reply.raw
    sign_in(author)

    delete "/posts/#{reply.id}.json"

    expect(response.status).to eq(200)
    expect(reply.reload).to be_trashed
    expect(reply.deleted_by_id).to eq(author.id)
    expect(reply.raw).to eq(original_raw)
  end

  context "with personal messages" do
    let(:pm) { Fabricate(:private_message_topic, user: ordinary_user, recipient: author) }

    let(:pm_reply) do
      Fabricate(:post, topic: pm, user: ordinary_user)
      create_post(topic: pm, user: author)
    end

    before do
      PostDestroyer.new(author, pm_reply).destroy
      pm_reply.reload
      expect(pm_reply).to be_trashed
    end

    it "allows authors to access their own withdrawn private replies" do
      sign_in(author)

      get "/posts/#{pm_reply.id}.json"

      expect(response.status).to eq(200)
    end

    it "does not expose withdrawn private replies to other participants" do
      sign_in(ordinary_user)

      get "/posts/#{pm_reply.id}.json"
      expect(response.status).to eq(404)

      get "/private-posts.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body["private_posts"].map { |p| p["id"] }).not_to include(pm_reply.id)
    end

    it "does not grant private message access to trusted peers" do
      sign_in(trusted_peer)

      get "/posts/#{pm_reply.id}.json"
      expect(response.status).to eq(404)

      put "/posts/#{pm_reply.id}/recover.json"
      expect(response.status).to eq(404)

      expect(pm_reply.reload).to be_trashed
    end

    it "revokes withdrawn reply access when the author loses message access" do
      pm.topic_allowed_users.find_by!(user_id: author.id).destroy!
      pm.reload
      author.reload
      pm_reply.reload

      guardian = Guardian.new(author)

      expect(guardian.can_see_post?(pm_reply)).to be_falsey
      expect(guardian.can_recover_post?(pm_reply)).to be_falsey

      sign_in(author)

      get "/posts/#{pm_reply.id}.json"
      expect(response.status).to eq(404)

      put "/posts/#{pm_reply.id}/recover.json"
      expect(response.status).to eq(404)

      expect(pm_reply.reload).to be_trashed
    end
  end

  context "with restricted categories" do
    fab!(:private_group, :group)
    fab!(:private_category) { Fabricate(:private_category, group: private_group) }

    before do
      private_group.add(author)
      private_group.add(ordinary_user)
    end

    it "does not override category access restrictions for withdrawn replies" do
      first_post = create_post(user: ordinary_user, category: private_category.id)

      own_reply = create_post(topic: first_post.topic, user: author)

      PostDestroyer.new(author, own_reply).destroy

      expect(own_reply.reload).to be_trashed
      expect(Guardian.new(author).can_see_post?(own_reply)).to be_truthy

      private_group.remove(author)
      author.reload

      guardian = Guardian.new(author)

      expect(guardian.can_see_post?(own_reply)).to be_falsey
      expect(guardian.can_recover_post?(own_reply)).to be_falsey

      sign_in(author)

      get "/posts/#{own_reply.id}.json"
      expect(response.status).to eq(404)

      put "/posts/#{own_reply.id}/recover.json"
      expect(response.status).to eq(404)

      expect(own_reply.reload).to be_trashed
    end

    it "does not override category access restrictions for withdrawn topics" do
      first_post = create_post(user: author, category: private_category.id)

      own_topic = first_post.topic

      PostDestroyer.new(author, first_post).destroy

      expect(own_topic.reload).to be_trashed
      expect(Guardian.new(author).can_see_topic?(own_topic)).to be_truthy

      private_group.remove(author)
      author.reload

      guardian = Guardian.new(author)

      expect(guardian.can_see_topic?(own_topic)).to be_falsey
      expect(guardian.can_recover_topic?(own_topic)).to be_falsey

      sign_in(author)

      get "/t/#{own_topic.id}.json"
      expect(response.status).to eq(404)

      expect(own_topic.reload).to be_trashed
    end
  end

  context "when content has been withdrawn" do
    before do
      PostDestroyer.new(author, reply).destroy
      reply.reload
    end

    it "does not allow authors to delete their already withdrawn replies again" do
      expect(Guardian.new(author).can_delete_post?(reply)).to be_falsey
    end

    it "does not allow authors to edit their withdrawn replies" do
      expect(Guardian.new(author).can_edit_post?(reply)).to be_falsey
    end

    it "does not grant permanent deletion permission" do
      SiteSetting.can_permanently_delete = true

      expect(Guardian.new(author).can_permanently_delete_post?(reply)).to be_falsey
    end

    it "does not allow withdrawn replies to be edited through the API" do
      original_raw = reply.raw

      sign_in(author)

      put "/posts/#{reply.id}.json",
          params: {
            post: {
              raw: "Unauthorized modification of withdrawn content.",
            },
          }

      expect(response.status).to eq(404)
      expect(reply.reload.raw).to eq(original_raw)
    end

    it "revokes access and recovery when the author leaves the trusted group" do
      trusted_group.remove(author)
      author.reload

      guardian = Guardian.new(author)

      expect(guardian.can_see_post?(reply)).to be_falsey
      expect(guardian.can_recover_post?(reply)).to be_falsey

      sign_in(author)

      get "/posts/#{reply.id}.json"
      expect(response.status).to eq(404)

      put "/posts/#{reply.id}/recover.json"
      expect(response.status).to eq(404)

      get "/t/#{topic.id}.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("post_stream", "stream")).not_to include(reply.id)

      expect(reply.reload).to be_trashed
    end
  end

  context "with revision history" do
    let(:revision) do
      reply.revise(
        author,
        { raw: "A revised version containing private withdrawn content." },
        force_new_version: true,
      )

      reply.revisions.last
    end

    before do
      revision
      PostDestroyer.new(author, reply).destroy
      reply.reload
    end

    it "does not expose withdrawn revision history to ordinary users" do
      sign_in(ordinary_user)

      get "/posts/#{reply.id}/revisions/#{revision.number}.json"

      expect(response.status).to eq(404)
    end

    it "does not expose withdrawn revision history to trusted peers" do
      sign_in(trusted_peer)

      get "/posts/#{reply.id}/revisions/#{revision.number}.json"

      expect(response.status).to eq(404)
    end

    it "does not expose withdrawn revision history to anonymous users" do
      get "/posts/#{reply.id}/revisions/#{revision.number}.json"

      expect(response.status).to eq(404)
    end

    it "allows authors to access their own withdrawn revision history" do
      sign_in(author)

      get "/posts/#{reply.id}/revisions/#{revision.number}.json"

      expect(response.status).to eq(200)
    end

    it "does not grant ordinary users revision-history permission" do
      guardian = Guardian.new(ordinary_user)

      expect(guardian.can_view_edit_history?(reply)).to be_falsey
      revision.reload
      revision.post = reply

      expect(guardian.can_see_post_revision?(revision)).to be_falsey
    end

    it "does not grant trusted peers revision-history permission" do
      guardian = Guardian.new(trusted_peer)

      expect(guardian.can_view_edit_history?(reply)).to be_falsey
      revision.reload
      revision.post = reply

      expect(guardian.can_see_post_revision?(revision)).to be_falsey
    end

    it "preserves staff revision-history permission" do
      guardian = Guardian.new(admin)

      expect(guardian.can_view_edit_history?(reply)).to be_truthy
      revision.reload
      revision.post = reply

      expect(guardian.can_see_post_revision?(revision)).to be_truthy
    end
  end

  it "preserves revision records and staff access to deleted content" do
    reply.revise(
      author,
      { raw: "This is a revised version of the original reply." },
      force_new_version: true,
    )

    revision = reply.revisions.last

    expect(revision).to be_present

    PostDestroyer.new(author, reply).destroy

    expect(PostRevision.exists?(revision.id)).to eq(true)

    sign_in(admin)

    get "/posts/#{reply.id}.json"

    expect(response.status).to eq(200)

    get "/posts/#{reply.id}/revisions/#{revision.number}.json"

    expect(response.status).to eq(200)
  end
end
