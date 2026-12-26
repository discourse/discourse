# frozen_string_literal: true

RSpec.shared_examples "finding and showing post" do
  let!(:post) { post_by_user }

  it "ensures the user can't see the post" do
    topic = post.topic
    topic.convert_to_private_message(Discourse.system_user)
    topic.remove_allowed_user(Discourse.system_user, user.username)
    get url
    expect(response.status).to eq(404)
  end

  it "returns 200 for an accessible post" do
    get url
    expect(response.status).to eq(200)
  end

  it "returns 404 when post's topic is deleted" do
    post.topic.destroy!
    get url
    expect(response.status).to eq(404)
  end

  context "with deleted post" do
    before { post.trash!(user) }

    it "can't find deleted posts as an anonymous user" do
      get url
      expect(response.status).to eq(404)
    end

    it "can't find deleted posts as a regular user" do
      sign_in(user)
      get url
      expect(response.status).to eq(404)
    end

    it "can find posts as a moderator" do
      sign_in(moderator)
      get url
      expect(response.status).to eq(200)
    end

    it "can find posts as a admin" do
      sign_in(admin)
      get url
      expect(response.status).to eq(200)
    end

    context "with category group moderator" do
      fab!(:group_user)
      let(:user_gm) { group_user.user }
      let(:group) { group_user.group }

      before do
        SiteSetting.enable_category_group_moderation = true
        sign_in(user_gm)
      end

      it "can find posts in the allowed category" do
        post.topic.category.update!(topic_id: topic.id)
        Fabricate(:category_moderation_group, category: post.topic.category, group:)
        get url
        expect(response.status).to eq(200)
      end

      it "can't find posts outside of the allowed category" do
        get url
        expect(response.status).to eq(404)
      end
    end
  end
end

RSpec.describe PostsController do
  fab!(:admin)
  fab!(:moderator) { Fabricate(:moderator, refresh_auto_groups: true) }
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:user_trust_level_0, :trust_level_0)
  fab!(:user_trust_level_1, :trust_level_1)
  fab!(:category)
  fab!(:topic)
  fab!(:post_by_user) { Fabricate(:post, user: user) }
  let(:public_post) { Fabricate(:post, user: user, topic: topic) }
  let(:topicless_post) { Fabricate(:post, user: user, raw: "<p>Car 54, where are you?</p>") }

  let(:private_topic) { Fabricate(:topic, archetype: Archetype.private_message, category_id: nil) }
  let(:private_post) { Fabricate(:post, user: user, topic: private_topic) }

  shared_examples "action requires login" do |method, url, params = {}|
    it "raises an exception when not logged in" do
      public_send(method, url, **params)
      expect(response.status).to eq(403)
    end
  end

  describe "#show" do
    include_examples "finding and showing post" do
      let(:url) { "/posts/#{post.id}.json" }
    end

    it "does not reveal private post existence to anonymous users" do
      get "/posts/#{private_post.id}.json"

      expect(response.status).to eq(404)
      expect(response.body).not_to include(private_post.raw)

      get "/posts/#{Post.maximum(:id) + 1}.json"

      expect(response.status).to eq(404)
    end

    it "gets all the expected fields" do
      # non fabricated test
      new_post = create_post

      get "/posts/#{new_post.id}.json"
      parsed = response.parsed_body

      expect(parsed["topic_slug"]).to eq(new_post.topic.slug)
      expect(parsed["moderator"]).to eq(false)
      expect(parsed["username"]).to eq(new_post.user.username)
      expect(parsed["cooked"]).to eq(new_post.cooked)
    end

    it "omits reply-to details when the parent post became a whisper, except for whisperers" do
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
      parent = Fabricate(:post, topic: post_by_user.topic)
      reply =
        Fabricate(
          :post,
          topic: post_by_user.topic,
          reply_to_post_number: parent.post_number,
          reply_to_user_id: parent.user_id,
        )
      parent.revise(admin, post_type: Post.types[:whisper])

      sign_in(user)
      get "/posts/#{reply.id}.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body.keys).not_to include("reply_to_user", "reply_to_post_number")

      sign_in(admin)
      get "/posts/#{reply.id}.json"

      expect(response.parsed_body).to include(
        "reply_to_post_number" => parent.post_number,
        "reply_to_user" => a_hash_including("username" => parent.user.username),
      )
    end

    it "localizes posts from Accept-Language for clients classified as crawlers" do
      SiteSetting.allowed_user_locales = "all"
      SiteSetting.set_locale_from_param = true
      SiteSetting.set_locale_from_accept_language_header = true
      SiteSetting.content_localization_enabled = true
      SiteSetting.content_localization_crawler_param = true
      SiteSetting.content_localization_supported_locales = "ja"
      localized_post = Fabricate(:post, raw: "Original post body", locale: "en")
      Fabricate(:post_localization, post: localized_post, locale: "ja", cooked: "<p>翻訳された本文</p>")

      get "/posts/#{localized_post.id}",
          headers: {
            "HTTP_USER_AGENT" => "curl/8.0",
            "HTTP_ACCEPT" => "*/*",
            "HTTP_ACCEPT_LANGUAGE" => "ja",
          }

      expect(response.status).to eq(200)
      expect(response.parsed_body["cooked"]).to eq("<p>翻訳された本文</p>")
    end

    context "with version parameter" do
      let(:post_with_revisions) { Fabricate(:post, user: user, version: 2) }
      let(:post_revision) { Fabricate(:post_revision, post: post_with_revisions) }

      it "returns the reverted content for a visible revision" do
        post_revision
        sign_in(user)
        get "/posts/#{post_with_revisions.id}.json?version=1"
        expect(response.status).to eq(200)
        expect(response.parsed_body["cooked"]).to eq("<p>BEFORE</p>")
      end

      it "rejects a version restored from a hidden revision" do
        hidden_raw = "hidden moderator-redacted secret"
        hidden_cooked = "<p>#{hidden_raw}</p>"
        post_with_hidden_revision =
          Fabricate(:post, user: user, version: 3, raw: "public current version")
        Fabricate(
          :post_revision,
          post: post_with_hidden_revision,
          number: 2,
          hidden: true,
          modifications: {
            "cooked" => ["<p>public first version</p>", hidden_cooked],
            "raw" => ["public first version", hidden_raw],
          },
        )
        Fabricate(
          :post_revision,
          post: post_with_hidden_revision,
          number: 3,
          modifications: {
            "cooked" => [hidden_cooked, "<p>public current version</p>"],
            "raw" => [hidden_raw, "public current version"],
          },
        )

        get "/posts/#{post_with_hidden_revision.id}.json", params: { version: 2 }

        aggregate_failures do
          expect(response).to be_forbidden
          expect(response.body).not_to include(hidden_raw)
        end
      end

      context "when the revision is hidden" do
        before { post_revision.update!(hidden: true) }

        it "rejects access for a regular user" do
          sign_in(user)
          get "/posts/#{post_with_revisions.id}.json?version=1"
          expect(response).to be_forbidden
        end

        it "rejects access for an anonymous user" do
          get "/posts/#{post_with_revisions.id}.json?version=1"
          expect(response).to be_forbidden
        end

        it "rejects access for a category group moderator" do
          SiteSetting.enable_category_group_moderation = true
          group = Fabricate(:group)
          category_moderator = Fabricate(:user, groups: [group])
          Fabricate(
            :category_moderation_group,
            category: post_with_revisions.topic.category,
            group:,
          )

          sign_in(category_moderator)
          get "/posts/#{post_with_revisions.id}.json?version=1"
          expect(response).to be_forbidden
        end

        it "allows access for staff" do
          sign_in(admin)
          get "/posts/#{post_with_revisions.id}.json?version=1"
          expect(response.status).to eq(200)
          expect(response.parsed_body["cooked"]).to eq("<p>BEFORE</p>")
        end
      end

      context "when edit history is not visible to the public" do
        before { SiteSetting.edit_history_visible_to_public = false }

        it "rejects access for an anonymous user" do
          post_revision
          get "/posts/#{post_with_revisions.id}.json?version=1"
          expect(response).to be_forbidden
        end

        it "rejects access for a regular user who is not the poster" do
          other_user = Fabricate(:user)
          sign_in(other_user)
          post_revision
          get "/posts/#{post_with_revisions.id}.json?version=1"
          expect(response).to be_forbidden
        end

        it "allows access for staff" do
          post_revision
          sign_in(admin)
          get "/posts/#{post_with_revisions.id}.json?version=1"
          expect(response.status).to eq(200)
        end
      end
    end
  end

  describe "#by_number" do
    include_examples "finding and showing post" do
      let(:url) { "/posts/by_number/#{post.topic_id}/#{post.post_number}.json" }
    end
  end

  describe "whisper visibility" do
    it "blocks removed whisperers from their own whisper", :aggregate_failures do
      whisper_group = Fabricate(:group)
      whisper_author = Fabricate(:user, trust_level: TrustLevel[1])
      topic = Fabricate(:topic)
      Fabricate(:post, topic: topic)
      original_raw = "staff-only whisper body"
      edited_raw = "edited whisper body"
      whisper =
        Fabricate(
          :post,
          topic: topic,
          user: whisper_author,
          post_type: Post.types[:whisper],
          raw: original_raw,
        )

      SiteSetting.whispers_allowed_groups = whisper_group.id.to_s
      whisper_group.add(whisper_author)
      whisper_group.remove(whisper_author)
      sign_in(User.find(whisper_author.id))

      get "/posts/#{whisper.id}.json"
      expect(response.status).to eq(404)
      expect(response.body).not_to include(whisper.raw)

      get "/posts/by_number/#{topic.id}/#{whisper.post_number}.json"
      expect(response.status).to eq(404)
      expect(response.body).not_to include(whisper.raw)

      get "/raw/#{topic.id}/#{whisper.post_number}"
      expect(response.status).to eq(404)
      expect(response.body).not_to include(whisper.raw)

      put "/posts/#{whisper.id}.json", params: { post: { raw: edited_raw } }
      expect(response).to be_forbidden
      expect(response.body).not_to include(edited_raw)
      expect(whisper.reload.raw).to eq(original_raw)
    end
  end

  describe "#by_date" do
    include_examples "finding and showing post" do
      let(:url) { "/posts/by-date/#{post.topic_id}/#{post.created_at.strftime("%Y-%m-%d")}.json" }
    end

    it "returns the expected post" do
      first_post = Fabricate(:post, created_at: 10.days.ago)
      second_post = Fabricate(:post, topic: first_post.topic, created_at: 4.days.ago)
      _third_post = Fabricate(:post, topic: first_post.topic, created_at: 3.days.ago)

      get "/posts/by-date/#{second_post.topic_id}/#{(second_post.created_at - 2.days).strftime("%Y-%m-%d")}.json"
      json = response.parsed_body

      expect(response.status).to eq(200)
      expect(json["id"]).to eq(second_post.id)
    end

    it "returns no post if date is > at last created post" do
      get "/posts/by-date/#{post.topic_id}/2245-11-11.json"
      _json = response.parsed_body
      expect(response.status).to eq(404)
    end
  end

  describe "#reply_history" do
    include_examples "finding and showing post" do
      let(:url) { "/posts/#{post.id}/reply-history.json" }
    end

    it "returns the replies with allowlisted user custom fields" do
      parent = Fabricate(:post)
      child = Fabricate(:post, topic: parent.topic, reply_to_post_number: parent.post_number)

      parent.user.upsert_custom_fields(hello: "world", hidden: "dontshow")
      SiteSetting.public_user_custom_fields = "hello"

      get "/posts/#{child.id}/reply-history.json"
      expect(response.status).to eq(200)

      json = response.parsed_body
      expect(json[0]["id"]).to eq(parent.id)
      expect(json[0]["user_custom_fields"]["hello"]).to eq("world")
      expect(json[0]["user_custom_fields"]["hidden"]).to be_blank
    end
  end

  describe "#reply_ids" do
    include_examples "finding and showing post" do
      let(:url) { "/posts/#{post.id}/reply-ids.json" }
    end

    it "returns ids of post's replies" do
      post = Fabricate(:post)
      reply1 = Fabricate(:post, topic: post.topic, reply_to_post_number: post.post_number)
      reply2 = Fabricate(:post, topic: post.topic, reply_to_post_number: post.post_number)
      PostReply.create(post_id: post.id, reply_post_id: reply1.id)
      PostReply.create(post_id: post.id, reply_post_id: reply2.id)

      get "/posts/#{post.id}/reply-ids.json"

      expect(response.status).to eq(200)
      expect(response.parsed_body).to eq(
        [{ "id" => reply1.id, "level" => 1 }, { "id" => reply2.id, "level" => 1 }],
      )
    end
  end

  describe "#replies" do
    include_examples "finding and showing post" do
      let(:url) { "/posts/#{post.id}/replies.json" }
    end

    it "asks post for replies" do
      parent = Fabricate(:post)
      child = Fabricate(:post, topic: parent.topic, reply_to_post_number: parent.post_number)
      PostReply.create!(post: parent, reply: child)

      child.user.upsert_custom_fields(hello: "world", hidden: "dontshow")
      SiteSetting.public_user_custom_fields = "hello"

      get "/posts/#{parent.id}/replies.json"
      expect(response.status).to eq(200)

      json = response.parsed_body
      expect(json[0]["id"]).to eq(child.id)
      expect(json[0]["user_custom_fields"]["hello"]).to eq("world")
      expect(json[0]["user_custom_fields"]["hidden"]).to be_blank
    end

    it "fills the reply page after filtering hidden replies, retaining author and moderator access" do
      parent = Fabricate(:post)
      hidden_replies = Fabricate.times(21, :post, topic: parent.topic, user: user, hidden: true)
      visible_replies = Fabricate.times(20, :post, topic: parent.topic)
      (hidden_replies + visible_replies).each do |reply|
        PostReply.create!(post: parent, reply: reply)
      end

      get "/posts/#{parent.id}/replies.json"
      expect(response.status).to eq(200)
      expect(response.parsed_body.pluck("id")).to eq(visible_replies.map(&:id))

      [user, Fabricate(:moderator)].each do |viewer|
        sign_in(viewer)
        get "/posts/#{parent.id}/replies.json"
        expect(response.status).to eq(200)
        expect(response.parsed_body.pluck("id")).to eq(hidden_replies.first(20).map(&:id))
      end
    end

    it "supports pagination" do
      parent = Fabricate(:post)

      child_posts = []

      30.times do
        reply = Fabricate(:post, topic: parent.topic, reply_to_post_number: parent.post_number)
        PostReply.create!(post: parent, reply:)
        child_posts << reply
      end

      get "/posts/#{parent.id}/replies.json", params: { after: parent.post_number }
      expect(response.status).to eq(200)
      replies = response.parsed_body

      expect(replies.map { |reply| reply["id"] }).to eq(child_posts[0..19].map(&:id))

      after = replies.last["post_number"]

      get "/posts/#{parent.id}/replies.json", params: { after: }
      expect(response.status).to eq(200)
      replies = response.parsed_body

      expect(replies.map { |reply| reply["id"] }).to eq(child_posts[20..-1].map(&:id))
      expect(replies[0][:post_number]).to eq(after + 1)

      get "/posts/#{parent.id}/replies.json", params: { after: 999_999 }

      expect(response.status).to eq(200)
      expect(response.parsed_body.size).to eq(0)
    end
  end

  describe "#destroy" do
    include_examples "action requires login", :delete, "/posts/123.json"

    describe "when logged in" do
      let(:topic) { Fabricate(:topic) }

      it "raises an error when the user doesn't have permission to see the post" do
        pm = Fabricate(:private_message_topic)
        post = Fabricate(:post, topic: pm, post_number: 3)

        sign_in(user)

        delete "/posts/#{post.id}.json"
        expect(response.status).to eq(404)
      end

      it "raises an error when the self deletions are disabled" do
        SiteSetting.max_post_deletions_per_day = 0
        post = Fabricate(:post, user: user, topic: topic, post_number: 3)
        sign_in(user)

        delete "/posts/#{post.id}.json"
        expect(response).to be_forbidden
      end

      it "deletes another user's post for a member of delete_all_posts_and_topics_allowed_groups" do
        group = Fabricate(:group)
        group.add(user)
        SiteSetting.delete_all_posts_and_topics_allowed_groups = "1|2|#{group.id}"
        post = Fabricate(:post, topic: topic, post_number: 3)
        sign_in(user)

        delete "/posts/#{post.id}.json"

        expect(response.status).to eq(200)
        expect(post.reload.deleted_at).to be_present
      end

      it "uses a PostDestroyer" do
        post = Fabricate(:post, topic_id: topic.id, post_number: 3)
        sign_in(moderator)

        destroyer = mock
        PostDestroyer.expects(:new).returns(destroyer)
        destroyer.expects(:destroy)

        delete "/posts/#{post.id}.json"
      end

      context "with permanently destroy" do
        fab!(:topic)
        fab!(:post) { Fabricate(:post, topic_id: topic.id, post_number: 3) }

        before { SiteSetting.can_permanently_delete = true }

        it "does not work for a post that was not deleted yet" do
          sign_in(admin)

          delete "/posts/#{post.id}.json", params: { force_destroy: true }
          expect(response.status).to eq(403)
        end

        it "needs some time to pass to permanently delete a topic" do
          sign_in(admin)

          delete "/posts/#{post.id}.json"
          expect(response.status).to eq(200)
          expect(post.reload.deleted_by_id).to eq(admin.id)

          delete "/posts/#{post.id}.json", params: { force_destroy: true }
          expect(response.status).to eq(403)

          post.update!(deleted_at: 10.minutes.ago)

          delete "/posts/#{post.id}.json", params: { force_destroy: true }
          expect(response.status).to eq(200)
          expect { post.reload }.to raise_error(ActiveRecord::RecordNotFound)
        end

        it "needs two users to permanently delete a topic" do
          sign_in(admin)

          delete "/posts/#{post.id}.json"
          expect(response.status).to eq(200)
          expect(post.reload.deleted_by_id).to eq(admin.id)

          sign_in(Fabricate(:admin))

          delete "/posts/#{post.id}.json", params: { force_destroy: true }
          expect(response.status).to eq(200)
          expect { post.reload }.to raise_error(ActiveRecord::RecordNotFound)
        end

        it "moderators cannot permanently delete topics" do
          sign_in(admin)

          delete "/posts/#{post.id}.json"
          expect(response.status).to eq(200)
          expect(post.reload.deleted_by_id).to eq(admin.id)

          sign_in(moderator)

          delete "/posts/#{post.id}.json", params: { force_destroy: true }
          expect(response.status).to eq(403)
        end

        it "creates a log and clean up previously recorded sensitive information" do
          sign_in(admin)

          delete "/posts/#{post.id}.json"
          expect(response.status).to eq(200)
          expect(post.reload.deleted_by_id).to eq(admin.id)

          post.update!(deleted_at: 10.minutes.ago)

          delete "/posts/#{post.id}.json", params: { force_destroy: true }
          expect(response.status).to eq(200)

          expect(UserHistory.last).to have_attributes(
            action: UserHistory.actions[:delete_post_permanently],
            acting_user_id: admin.id,
          )

          expect(UserHistory.where(post_id: post.id, details: "(permanently deleted)").count).to eq(
            2,
          )
        end
      end
    end
  end

  describe "#destroy_many" do
    it_behaves_like "action requires login",
                    :delete,
                    "/posts/destroy_many.json",
                    params: {
                      post_ids: [123, 345],
                    }

    context "when logged in" do
      fab!(:poster, :moderator)
      fab!(:post1) { Fabricate(:post, user: poster, post_number: 1) }
      fab!(:post2) do
        Fabricate(
          :post,
          topic: post1.topic,
          user: poster,
          post_number: 2,
          reply_to_post_number: post1.post_number,
        )
      end

      it "raises invalid parameters no post_ids" do
        sign_in(poster)
        delete "/posts/destroy_many.json"
        expect(response.status).to eq(400)
        expect(response.message.downcase).to eq("bad request")
      end

      it "raises invalid parameters with missing ids" do
        sign_in(poster)
        delete "/posts/destroy_many.json", params: { post_ids: [12_345] }
        expect(response.status).to eq(400)
      end

      it "raises an error when the user doesn't have permission to delete the posts" do
        sign_in(user)
        delete "/posts/destroy_many.json", params: { post_ids: [post1.id, post2.id] }
        expect(response).to be_forbidden
      end

      it "deletes the post" do
        sign_in(poster)
        PostDestroyer.any_instance.expects(:destroy).twice
        delete "/posts/destroy_many.json", params: { post_ids: [post1.id, post2.id] }
        expect(response.status).to eq(200)
      end

      it "deletes the posts for a member of delete_all_posts_and_topics_allowed_groups" do
        group = Fabricate(:group)
        group.add(user)
        SiteSetting.delete_all_posts_and_topics_allowed_groups = "1|2|#{group.id}"
        sign_in(user)

        delete "/posts/destroy_many.json", params: { post_ids: [post1.id, post2.id] }

        expect(response.status).to eq(200)
        expect(post1.reload.deleted_at).to be_present
        expect(post2.reload.deleted_at).to be_present
      end

      context "when the author can no longer see the topic" do
        fab!(:author) { Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true) }
        fab!(:restricted_category) { Fabricate(:private_category, group: Fabricate(:group)) }
        fab!(:author_topic) do
          Fabricate(:topic, user: author, category: Fabricate(:category), created_at: 1.hour.ago)
        end
        fab!(:author_post) { Fabricate(:post, topic: author_topic, user: author, post_number: 1) }

        before do
          author_topic.update!(posts_count: 1)
          sign_in(admin)
          put "/t/#{author_topic.id}.json", params: { category_id: restricted_category.id }
          sign_in(author)
        end

        it "does not delete the first post of the topic" do
          original_raw = author_post.reload.raw

          delete "/posts/destroy_many.json", params: { post_ids: [author_post.id] }

          expect(response.status).to eq(403)
          expect(author_post.reload.user_deleted).to eq(false)
          expect(author_post.raw).to eq(original_raw)
          expect(author_topic.reload.closed?).to eq(false)
        end
      end

      # bookmark
      it "triggers DiscourseEvent with :posts_destroyed and correct params" do
        sign_in(poster)
        events =
          DiscourseEvent.track_events do
            delete "/posts/destroy_many.json", params: { post_ids: [post1.id, post2.id] }
          end
        event = events.find { |e| e[:event_name] == :posts_destroyed }
        expect(event).to be_present
        expect(event[:params][0].length).to eq(2)
        expect(event[:params][1]).to eq(poster)
      end

      it "updates the highest read data for the forum" do
        sign_in(poster)
        Topic.expects(:reset_highest).twice
        delete "/posts/destroy_many.json", params: { post_ids: [post1.id, post2.id] }
      end

      context "with replies" do
        fab!(:post_reply) { PostReply.create(post: post1, reply: post2) }

        before { sign_in(poster) }

        it "deletes the post and the reply to it" do
          expect do
            delete "/posts/destroy_many.json",
                   params: {
                     post_ids: [post1.id],
                     reply_post_ids: [post1.id],
                   }
          end.to change { Post.count }.by(-2).and change { Topic.count }.by(-1)
        end
      end

      context "when deleting flagged posts" do
        before do
          sign_in(moderator)
          PostActionCreator.off_topic(moderator, post1)
          PostActionCreator.off_topic(moderator, post2)
          Jobs::SendSystemMessage.clear
        end

        it "defers the child posts by default" do
          expect(ReviewableFlaggedPost.pending.count).to eq(2)
          delete "/posts/destroy_many.json", params: { post_ids: [post1.id, post2.id] }
          expect(Jobs::SendSystemMessage.jobs.size).to eq(1)
          expect(ReviewableFlaggedPost.pending.count).to eq(0)
        end

        it "can defer all posts based on `agree_with_first_reply_flag` param" do
          expect(ReviewableFlaggedPost.pending.count).to eq(2)
          delete "/posts/destroy_many.json",
                 params: {
                   post_ids: [post1.id, post2.id],
                   agree_with_first_reply_flag: false,
                 }
          PostActionCreator.off_topic(moderator, post1)
          PostActionCreator.off_topic(moderator, post2)
          Jobs::SendSystemMessage.clear
        end
      end
    end
  end

  describe "#recover" do
    include_examples "action requires login", :put, "/posts/123/recover.json"

    describe "when logged in" do
      it "raises an error when the user doesn't have permission to see the post" do
        post = Fabricate(:post, topic: Fabricate(:private_message_topic), post_number: 3)
        sign_in(user)

        put "/posts/#{post.id}/recover.json"
        expect(response.status).to eq(404)
      end

      it "raises an error when self deletion/recovery is disabled" do
        SiteSetting.max_post_deletions_per_day = 0
        post = Fabricate(:post, user: user, topic: topic, post_number: 3)
        sign_in(user)

        put "/posts/#{post.id}/recover.json"
        expect(response).to be_forbidden
      end

      it "recovers a post correctly" do
        topic_id = create_post.topic_id
        post = create_post(topic_id: topic_id)
        sign_in(user)

        PostDestroyer.new(user, post).destroy
        put "/posts/#{post.id}/recover.json"
        post.reload
        expect(post.trashed?).to be_falsey
      end
    end
  end

  describe "#update" do
    include_examples "action requires login", :put, "/posts/2.json"

    let!(:post) { post_by_user }
    let(:update_params) do
      {
        post: {
          raw: "edited body",
          edit_reason: "typo",
        },
        image_sizes: {
          "http://image.com/image.jpg" => {
            "width" => 123,
            "height" => 456,
          },
        },
      }
    end

    context "when editing a whisper with delegated edit permissions" do
      fab!(:editor, :user)
      fab!(:edit_group, :group)
      let(:original_raw) { "staff-only whisper body" }
      let!(:whisper) { Fabricate(:whisper, topic: post.topic, user: admin, raw: original_raw) }

      before do
        SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
        edit_group.add(editor)
        sign_in(editor)
      end

      it "denies a wiki editor who cannot see whispers", :aggregate_failures do
        whisper.update!(wiki: true)
        SiteSetting.edit_wiki_post_allowed_groups = edit_group.id.to_s

        put "/posts/#{whisper.id}.json", params: { post: { raw: "attacker replacement" } }

        expect(response).to be_forbidden
        expect(response.body).not_to include(original_raw)
        expect(whisper.reload.raw).to eq(original_raw)
      end

      it "denies an edit-all user who cannot see whispers", :aggregate_failures do
        SiteSetting.edit_all_post_groups = edit_group.id.to_s

        put "/posts/#{whisper.id}.json", params: { post: { raw: "attacker replacement" } }

        expect(response).to be_forbidden
        expect(response.body).not_to include(original_raw)
        expect(whisper.reload.raw).to eq(original_raw)
      end

      it "denies a category group moderator who cannot see whispers", :aggregate_failures do
        SiteSetting.enable_category_group_moderation = true
        Fabricate(:category_moderation_group, category: post.topic.category, group: edit_group)

        put "/posts/#{whisper.id}.json", params: { post: { raw: "attacker replacement" } }

        expect(response).to be_forbidden
        expect(response.body).not_to include(original_raw)
        expect(whisper.reload.raw).to eq(original_raw)
      end

      it "allows an edit-all user who can see whispers to edit the whisper" do
        SiteSetting.whispers_allowed_groups = edit_group.id.to_s
        SiteSetting.edit_all_post_groups = edit_group.id.to_s
        updated_raw = "updated whisper body"

        put "/posts/#{whisper.id}.json", params: { post: { raw: updated_raw } }

        expect(response.status).to eq(200)
        expect(response.parsed_body["post"]["raw"]).to eq(updated_raw)
        expect(whisper.reload.raw).to eq(updated_raw)
      end
    end

    context "when a trust level 1 user edits a public wiki post" do
      it "does not publish a hidden new user profile onebox" do
        author = Fabricate(:user, trust_level: TrustLevel[3], refresh_auto_groups: true)
        editor = Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true)
        profile_user = Fabricate(:user, trust_level: TrustLevel[1])
        profile_user.user_stat.update!(post_count: 0)
        profile_user.user_profile.update!(
          bio_raw: "private new user biography",
          location: "private new user location",
          website: "https://private-new-user.example.com",
        )
        wiki_post = create_post(user: author, raw: "public wiki post")
        wiki_post.update!(wiki: true)
        Group[:trust_level_1].add(editor)
        editor.reload
        SiteSetting.edit_wiki_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_1]
        SiteSetting.hide_new_user_profiles = true
        CookedPostProcessor.any_instance.stubs(:get_size).returns([100, 100])
        Jobs.run_immediately!

        sign_in(editor)
        put "/posts/#{wiki_post.id}.json",
            params: {
              post: {
                raw: "#{Discourse.base_url}/u/#{profile_user.username}",
              },
            }

        expect(response.status).to eq(200), response.body

        sign_out
        get "/posts/#{wiki_post.id}.json"

        expect(response.status).to eq(200)
        expect(response.body).not_to include(profile_user.user_profile.bio_raw)
        expect(response.body).not_to include(profile_user.user_profile.location)
        expect(response.body).not_to include(profile_user.user_profile.website)
      end
    end

    context "when a wiki editor changes another user's topic title" do
      fab!(:author) { Fabricate(:user, trust_level: TrustLevel[3], refresh_auto_groups: true) }
      fab!(:editor) { Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true) }
      fab!(:wiki_post) do
        create_post(
          user: author,
          title: "Original topic title",
          raw: "Original wiki body",
        ).tap { |post| post.update!(wiki: true) }
      end

      before do
        Group[:trust_level_1].add(editor)
        SiteSetting.edit_wiki_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_1]
        sign_in(editor)
      end

      it "prevents title changes while allowing wiki body edits" do
        put "/posts/#{wiki_post.id}.json",
            params: {
              title: "Unauthorized topic title",
              post: {
                raw: "Unauthorized wiki body",
              },
            }

        expect(response).to be_forbidden
        expect(response.parsed_body["errors"]).to be_present
        expect(wiki_post.reload.topic.title).to eq("Original topic title")
        expect(wiki_post.raw).to eq("Original wiki body")

        put "/posts/#{wiki_post.id}.json", params: { post: { raw: "Authorized wiki body" } }

        expect(response.status).to eq(200), response.body
        expect(response.parsed_body.dig("post", "raw")).to eq("Authorized wiki body")
        expect(wiki_post.reload.topic.title).to eq("Original topic title")
      end
    end

    context "with default wiki-edit settings" do
      fab!(:private_group, :group)
      fab!(:author) do
        Fabricate(:user, trust_level: TrustLevel[3], refresh_auto_groups: true).tap do |user|
          private_group.add(user)
        end
      end
      fab!(:editor) { Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true) }
      fab!(:outsider) { Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true) }
      fab!(:private_category) { Fabricate(:private_category, group: private_group) }
      fab!(:public_category, :category)
      fab!(:wiki_post) do
        create_post(
          user: author,
          category: private_category,
          title: "Restricted topic title",
          raw: "Restricted wiki body",
        ).tap { |post| post.update!(wiki: true) }
      end

      before do
        private_group.add(editor)
        sign_in(editor)
      end

      it "does not let a trust level 1 wiki editor move another user's restricted topic to a public category" do
        expect(SiteSetting.edit_wiki_post_allowed_groups_map).to include(
          Group::AUTO_GROUPS[:trust_level_1],
        )

        put "/posts/#{wiki_post.id}.json",
            params: {
              post: {
                category_id: public_category.id,
                raw: "Restricted wiki body",
              },
            }

        expect(response).to be_forbidden
        expect(response.parsed_body["errors"]).to be_present
        expect(wiki_post.reload.topic.category_id).to eq(private_category.id)

        sign_in(outsider)
        get "/t/#{wiki_post.topic.id}.json"

        expect(response).to be_not_found
        expect(response.body).not_to include(wiki_post.reload.raw)
      end
    end

    describe "when logged in as a regular user" do
      before { sign_in(user) }

      it "does not allow TL0 or TL1 to update when edit time limit expired" do
        SiteSetting.post_edit_time_limit = 5
        SiteSetting.tl2_post_edit_time_limit = 30

        post = Fabricate(:post, created_at: 10.minutes.ago, user: user)

        user.update_columns(trust_level: 1)

        put "/posts/#{post.id}.json", params: update_params

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(I18n.t("too_late_to_edit"))
      end

      it "does not allow TL2 to update when edit time limit expired" do
        SiteSetting.post_edit_time_limit = 12
        SiteSetting.tl2_post_edit_time_limit = 8

        user.update_columns(trust_level: 2)

        post = Fabricate(:post, created_at: 10.minutes.ago, user: user)

        put "/posts/#{post.id}.json", params: update_params

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(I18n.t("too_late_to_edit"))
      end

      it "passes the image sizes through" do
        Post.any_instance.expects(:image_sizes=)
        put "/posts/#{post.id}.json", params: update_params
      end

      it "passes the edit reason through" do
        put "/posts/#{post.id}.json", params: update_params
        expect(response.status).to eq(200)
        post.reload
        expect(post.edit_reason).to eq("typo")
        expect(post.raw).to eq("edited body")
      end

      it "checks for an edit conflict" do
        update_params[:post][:original_text] = "old body"
        put "/posts/#{post.id}.json", params: update_params

        expect(response.status).to eq(409)
      end

      it "raises an error when the post parameter is missing" do
        update_params.delete(:post)
        put "/posts/#{post.id}.json", params: update_params
        expect(response.status).to eq(400)
        expect(response.message.downcase).to eq("bad request")
      end

      it "raises an error when the user doesn't have permission to see the post" do
        post = Fabricate(:private_message_post, post_number: 3)
        put "/posts/#{post.id}.json", params: update_params
        expect(response).to be_forbidden
      end

      it "raises an error when user is OP but can no longer see the post" do
        post = Fabricate(:private_message_post, user: user)
        post.topic.remove_allowed_user(admin, user)
        put "/posts/#{post.id}.json", params: update_params
        expect(response).to be_forbidden
      end

      it "updates post's raw attribute" do
        put "/posts/#{post.id}.json", params: { post: { raw: "edited body   " } }

        expect(response.status).to eq(200)
        expect(response.parsed_body["post"]["raw"]).to eq("edited body")
        expect(post.reload.raw).to eq("edited body")
      end

      it "extracts links from the new body" do
        param = update_params
        param[:post][:raw] = "I just visited this https://google.com so many cool links"

        put "/posts/#{post.id}.json", params: param

        expect(response.status).to eq(200)
        expect(TopicLink.count).to eq(1)
      end

      it "doesn't allow updating of deleted posts" do
        first_post = post.topic.ordered_posts.first
        PostDestroyer.new(moderator, first_post).destroy

        put "/posts/#{first_post.id}.json", params: update_params
        expect(response).not_to be_successful
      end
    end

    describe "when logged in as staff" do
      before { sign_in(moderator) }

      it "limits edit reasons while allowing staff to edit small action content" do
        small_action = Fabricate(:small_action, user: user)
        oversized_edit_reason = "a" * 1001

        put "/posts/#{small_action.id}.json",
            params: {
              post: {
                raw: "x",
                edit_reason: oversized_edit_reason,
              },
            }

        aggregate_failures do
          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to include(
            "Edit reason is too long (maximum is 1000 characters)",
          )
          expect(small_action.reload.edit_reason).not_to eq(oversized_edit_reason)
        end

        put "/posts/#{small_action.id}.json",
            params: {
              post: {
                raw: "x",
                edit_reason: "a" * 1000,
              },
            }

        expect(response.status).to eq(200), response.body
        expect(response.parsed_body["post"]["raw"]).to eq("x")
        expect(small_action.reload.edit_reason).to eq("a" * 1000)
      end

      it "runs other Post validations while allowing blank small action edits" do
        small_action = Fabricate(:small_action, user: user, raw: "some custom reason")
        Post.define_method(:custom_small_action_check) do
          errors.add(:base, "blocked") if raw == "blocked"
        end
        Post.validate(:custom_small_action_check)

        put "/posts/#{small_action.id}.json", params: { post: { raw: "blocked" } }
        expect(response.status).to eq(422)
        expect(small_action.reload.raw).to eq("some custom reason")

        put "/posts/#{small_action.id}.json", params: { post: { raw: "" } }
        expect(response.status).to eq(200)
        expect(small_action.reload.raw).to eq("")
      ensure
        Post.skip_callback(:validate, :before, :custom_small_action_check)
        if Post.method_defined?(:custom_small_action_check)
          Post.undef_method(:custom_small_action_check)
        end
      end

      it "supports updating posts in deleted topics" do
        first_post = post.topic.ordered_posts.first
        PostDestroyer.new(moderator, first_post).destroy

        put "/posts/#{first_post.id}.json", params: update_params
        expect(response.status).to eq(200)

        post.reload
        expect(post.raw).to eq("edited body")
      end

      it "prevents unrelated moderators from updating posts in deleted private messages" do
        private_message_post = Fabricate(:private_message_post, raw: "private message secret")
        private_message_reply =
          Fabricate(
            :post,
            topic: private_message_post.topic,
            user: private_message_post.user,
            raw: "private reply secret",
          )
        private_message_post.topic.trash!

        get "/posts/#{private_message_reply.id}.json"
        expect(response).to be_not_found
        expect(response.body).not_to include(private_message_reply.raw)

        put "/posts/#{private_message_reply.id}.json",
            params: {
              post: {
                raw: "moderator overwrite",
              },
            }

        expect(response).to be_forbidden
        expect(response.body).not_to include(private_message_reply.raw)
        expect(private_message_reply.reload.raw).to eq("private reply secret")
      end

      it "rolls back post changes when a first-post title edit is invalid" do
        Fabricate(:watched_word, action: WatchedWord.actions[:censor], word: "blockedword")

        first_post = create_post(user:, title: "Original topic title", raw: "Original topic body")
        original_title = first_post.topic.title
        original_raw = first_post.raw

        put "/posts/#{first_post.id}.json",
            params: {
              title: "A blockedword topic title",
              post: {
                raw: "Body from failed title edit",
                edit_reason: "moderator edit",
              },
            }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"].join).to include("blockedword")
        expect(first_post.reload.raw).to eq(original_raw)
        expect(first_post.version).to eq(1)
        expect(PostRevision.where(post_id: first_post.id).pluck(:number)).to eq([])

        put "/posts/#{first_post.id}.json",
            params: {
              title: original_title,
              post: {
                raw: "Body from valid title edit",
                edit_reason: "moderator edit",
              },
            }

        expect(response.status).to eq(200)
        expect(first_post.reload.raw).to eq("Body from valid title edit")
        expect(first_post.version).to eq(2)
        expect(PostRevision.where(post_id: first_post.id).pluck(:number)).to eq([2])

        get "/posts/#{first_post.id}/revisions/2.json"

        expect(response.status).to eq(200)
        expect(response.parsed_body["current_revision"]).to eq(2)
      end

      it "does not update the bump date for whispers" do
        created_at = freeze_time 1.day.ago
        post = Fabricate(:whisper, user: user)

        unfreeze_time
        put "/posts/#{post.id}.json", params: update_params

        expect(response.status).to eq(200)
        expect(post.topic.reload.bumped_at).to eq_time(created_at)
      end

      describe "bypass_bump parameter" do
        fab!(:wiki_post) { Fabricate(:post, user:, wiki: true) }

        before { wiki_post.topic.update!(bumped_at: 1.day.ago) }

        it "prevents bumping when bypass_bump=true" do
          expect {
            put "/posts/#{wiki_post.id}.json",
                params: {
                  bypass_bump: true,
                  post: {
                    raw: "updated content",
                  },
                }
          }.not_to change { wiki_post.topic.reload.bumped_at }
          expect(response.status).to eq(200)
        end

        it "accepts bypass_bump nested under post param" do
          expect {
            put "/posts/#{wiki_post.id}.json",
                params: {
                  post: {
                    raw: "updated content",
                    bypass_bump: true,
                  },
                }
          }.not_to change { wiki_post.topic.reload.bumped_at }
          expect(response.status).to eq(200)
        end

        it "respects top-level bypass_bump=false over nested bypass_bump=true" do
          expect {
            put "/posts/#{wiki_post.id}.json",
                params: {
                  bypass_bump: false,
                  post: {
                    raw: "updated content",
                    bypass_bump: true,
                  },
                },
                as: :json
          }.to change { wiki_post.topic.reload.bumped_at }
          expect(response.status).to eq(200)
        end

        it "bumps the topic when bypass_bump is not provided" do
          expect {
            put "/posts/#{wiki_post.id}.json", params: { post: { raw: "updated content" } }
          }.to change { wiki_post.topic.reload.bumped_at }
          expect(response.status).to eq(200)
        end

        context "as TL4 user" do
          fab!(:tl4_user, :trust_level_4)
          before { sign_in(tl4_user) }

          it "prevents bumping when bypass_bump=true" do
            expect {
              put "/posts/#{wiki_post.id}.json",
                  params: {
                    bypass_bump: true,
                    post: {
                      raw: "updated content",
                    },
                  }
            }.not_to change { wiki_post.topic.reload.bumped_at }
            expect(response.status).to eq(200)
          end
        end

        context "as regular user" do
          fab!(:old_wiki_post) do
            Fabricate(:post, user:, wiki: true, last_version_at: 10.minutes.ago)
          end

          before do
            sign_in(user)
            old_wiki_post.topic.update!(bumped_at: 1.day.ago)
          end

          it "ignores bypass_bump (topic still bumps)" do
            expect {
              put "/posts/#{old_wiki_post.id}.json",
                  params: {
                    bypass_bump: true,
                    post: {
                      raw: "updated content",
                    },
                  }
            }.to change { old_wiki_post.topic.reload.bumped_at }
            expect(response.status).to eq(200)
          end
        end
      end
    end

    describe "when logged in as group moderator" do
      fab!(:topic) { Fabricate(:topic, category: category) }
      fab!(:post) { Fabricate(:post, user: user, topic: topic) }
      fab!(:group_user)
      let(:user_gm) { group_user.user }
      let(:group) { group_user.group }

      before do
        SiteSetting.enable_category_group_moderation = true
        Fabricate(:category_moderation_group, category: post.topic.category, group:)
        post.topic.category.update!(topic_id: topic.id)
        sign_in(user_gm)
      end

      it "allows updating the category description" do
        put "/posts/#{post.id}.json", params: update_params
        expect(response.status).to eq(200)

        post.reload
        expect(post.raw).to eq("edited body")
        expect(UserHistory.where(action: UserHistory.actions[:post_edit]).count).to eq(1)
      end

      it "can not update category descriptions in other categories" do
        second_category = Fabricate(:category)
        topic.update!(category: second_category)

        put "/posts/#{post.id}.json", params: update_params
        expect(response.status).to eq(403)
      end
    end

    context "when logged in as a category group moderator who cannot see the topic" do
      fab!(:mod_group, :group)
      fab!(:cat_mod_user, :user)
      fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }
      fab!(:private_topic) { Fabricate(:topic, category: private_category) }
      fab!(:private_post) { Fabricate(:post, topic: private_topic) }

      before do
        SiteSetting.enable_category_group_moderation = true
        Fabricate(:category_moderation_group, category: private_category, group: mod_group)
        mod_group.add(cat_mod_user)
        sign_in(cat_mod_user)
      end

      it "prevents editing a post in a topic the user cannot see" do
        put "/posts/#{private_post.id}.json", params: { post: { raw: "edited body" } }

        expect(response.status).to eq(403)
        expect(private_post.reload.raw).not_to eq("edited body")
      end
    end

    context "when logged in as a category group moderator who can see the topic" do
      fab!(:mod_group, :group)
      fab!(:cat_mod_user, :user)
      fab!(:private_category) { Fabricate(:private_category, group: Fabricate(:group)) }
      fab!(:private_topic) { Fabricate(:topic, category: private_category) }
      fab!(:private_post) { Fabricate(:post, topic: private_topic) }

      before do
        SiteSetting.enable_category_group_moderation = true
        private_category.set_permissions(mod_group => :full)
        private_category.save!
        Fabricate(:category_moderation_group, category: private_category, group: mod_group)
        mod_group.add(cat_mod_user)
        sign_in(cat_mod_user)
      end

      it "allows editing a post in a topic the user can see" do
        put "/posts/#{private_post.id}.json", params: { post: { raw: "edited body" } }

        expect(response.status).to eq(200)
        expect(private_post.reload.raw).to eq("edited body")
      end
    end

    it "can not change category to a disallowed category" do
      post = create_post
      sign_in(post.user)

      category = Fabricate(:category)
      category.set_permissions(staff: :full)
      category.save!

      put "/posts/#{post.id}.json",
          params: {
            post: {
              category_id: category.id,
              raw: "this is a test edit to post",
            },
          }

      expect(response.status).not_to eq(200)
      expect(post.topic.category_id).not_to eq(category.id)
    end

    it "can not move to a category that requires topic approval" do
      post = create_post
      sign_in(post.user)

      category = Fabricate(:category)
      category.require_topic_approval = true
      category.save!

      put "/posts/#{post.id}.json",
          params: {
            post: {
              category_id: category.id,
              raw: "this is a test edit to post",
            },
          }

      expect(response.status).to eq(403)
      expect(post.topic.reload.category_id).not_to eq(category.id)
    end

    it "does not let a moderator move a topic to a category they cannot see" do
      post = create_post
      private_category = Fabricate(:private_category, group: Fabricate(:group))
      sign_in(moderator)

      put "/posts/#{post.id}.json",
          params: {
            post: {
              category_id: private_category.id,
              raw: "this is a test edit to post",
            },
          }

      expect(response.status).to eq(403)
      expect(post.topic.reload.category_id).not_to eq(private_category.id)
    end

    describe "trying to add a link without permission" do
      it "returns an error message if links are added to posts when not allowed" do
        post = create_post
        sign_in(post.user)
        SiteSetting.post_links_allowed_groups = Group::AUTO_GROUPS[:admins]

        put "/posts/#{post.id}",
            params: {
              post: {
                raw: "I'm editing this post to add www.linkhere.com",
              },
            }

        expect(response.status).to eq(422)
        expect(response.body).to include("Sorry, you can't include links in your posts.")
      end
    end

    describe "with Post.plugin_permitted_update_params" do
      before do
        plugin = Plugin::Instance.new
        plugin.add_permitted_post_update_param(:random_number) do |post, value|
          post.custom_fields[:random_number] = value
          post.save
        end
      end

      after { DiscoursePluginRegistry.reset! }

      it "calls blocks passed into `add_permitted_post_update_param`" do
        sign_in(post.user)
        put "/posts/#{post.id}.json",
            params: {
              post: {
                raw: "this is a random post",
                random_number: 244,
              },
            }

        expect(response.status).to eq(200)
        expect(post.reload.custom_fields[:random_number]).to eq("244")
      end
    end

    describe "reply_to_post_number" do
      fab!(:topic)
      fab!(:op) { Fabricate(:post, topic: topic, user: Fabricate(:user)) }
      fab!(:first_reply) do
        Fabricate(:post, topic: topic, user: Fabricate(:user), reply_to_post_number: op.post_number)
      end
      fab!(:editable_post) do
        Fabricate(
          :post,
          topic: topic,
          user: user,
          reply_to_post_number: op.post_number,
          reply_to_user_id: op.user_id,
        )
      end

      before { sign_in(user) }

      it "reparents the post to another earlier post" do
        put "/posts/#{editable_post.id}.json",
            params: {
              post: {
                raw: editable_post.raw,
                reply_to_post_number: first_reply.post_number,
              },
            }

        expect(response.status).to eq(200)
        editable_post.reload
        expect(editable_post.reply_to_post_number).to eq(first_reply.post_number)
        expect(editable_post.reply_to_user_id).to eq(first_reply.user_id)
      end

      it "clears the reply relationship when set to null" do
        put "/posts/#{editable_post.id}.json",
            params: {
              post: {
                raw: editable_post.raw,
                reply_to_post_number: nil,
              },
            }

        expect(response.status).to eq(200)
        editable_post.reload
        expect(editable_post.reply_to_post_number).to be_nil
        expect(editable_post.reply_to_user_id).to be_nil
      end

      it "returns an error when the target is invalid" do
        put "/posts/#{editable_post.id}.json",
            params: {
              post: {
                raw: editable_post.raw,
                reply_to_post_number: editable_post.post_number,
              },
            }

        expect(response.status).to eq(422)
        expect(editable_post.reload.reply_to_post_number).to eq(op.post_number)
      end
    end
  end

  describe "#destroy_bookmark" do
    fab!(:post)
    fab!(:bookmark) { Fabricate(:bookmark, user: user, bookmarkable: post) }

    before { sign_in(user) }

    it "deletes the bookmark" do
      bookmark_id = bookmark.id
      delete "/posts/#{post.id}/bookmark.json"
      expect(Bookmark.find_by(id: bookmark_id)).to eq(nil)
    end

    context "when the user still has bookmarks in the topic" do
      before { Fabricate(:bookmark, user: user, bookmarkable: Fabricate(:post, topic: post.topic)) }

      it "marks topic_bookmarked as true" do
        delete "/posts/#{post.id}/bookmark.json"
        expect(response.parsed_body["topic_bookmarked"]).to eq(true)
      end
    end
  end

  describe "#wiki" do
    include_examples "action requires login", :put, "/posts/2/wiki.json"

    describe "when logged in" do
      before { sign_in(user) }

      let!(:post) { post_by_user }

      it "returns 400 when wiki parameter is not present" do
        sign_in(admin)

        put "/posts/#{post.id}/wiki.json", params: {}

        expect(response.status).to eq(400)
      end

      it "raises an error if the user doesn't have permission to wiki the post" do
        put "/posts/#{post.id}/wiki.json", params: { wiki: "true" }
        expect(response).to be_forbidden
      end

      it "toggle wiki status should create a new version" do
        sign_in(admin)
        another_user = Fabricate(:user)
        another_post = Fabricate(:post, user: another_user)

        expect do
          put "/posts/#{another_post.id}/wiki.json", params: { wiki: "true" }
        end.to change { another_post.reload.version }.by(1)

        expect do
          put "/posts/#{another_post.id}/wiki.json", params: { wiki: "false" }
        end.to change { another_post.reload.version }.by(-1)

        sign_in(Fabricate(:admin))

        expect do
          put "/posts/#{another_post.id}/wiki.json", params: { wiki: "true" }
        end.to change { another_post.reload.version }.by(1)
      end

      it "can wiki a post" do
        sign_in(admin)
        put "/posts/#{post.id}/wiki.json", params: { wiki: "true" }

        post.reload
        expect(post.wiki).to eq(true)
      end

      it "can unwiki a post" do
        wikied_post = Fabricate(:post, user: user, wiki: true)
        sign_in(admin)

        put "/posts/#{wikied_post.id}/wiki.json", params: { wiki: "false" }

        wikied_post.reload
        expect(wikied_post.wiki).to eq(false)
      end
    end
  end

  describe "#post_type" do
    include_examples "action requires login", :put, "/posts/2/post_type.json"

    describe "when logged in" do
      before { sign_in(moderator) }

      let!(:post) { post_by_user }

      it "raises an error if the user doesn't have permission to change the post type" do
        sign_in(user)

        put "/posts/#{post.id}/post_type.json", params: { post_type: 2 }
        expect(response).to be_forbidden
      end

      it "returns 400 if post_type parameter is not present" do
        put "/posts/#{post.id}/post_type.json", params: {}

        expect(response.status).to eq(400)
      end

      it "returns 400 if post_type parameters is invalid" do
        put "/posts/#{post.id}/post_type.json", params: { post_type: -1 }

        expect(response.status).to eq(400)
      end

      it "rejects changing a reply to a small action" do
        put "/posts/#{post.id}/post_type.json", params: { post_type: Post.types[:small_action] }

        expect(response).to be_bad_request
        expect(post.reload.post_type).to eq(Post.types[:regular])
      end

      it "prevents moderators outside whisper groups from converting public replies to whispers" do
        whisper_group = Fabricate(:group)
        SiteSetting.whispers_allowed_groups = whisper_group.id.to_s
        topic = Fabricate(:topic)
        Fabricate(:post, topic:)
        public_reply = Fabricate(:post, topic:, raw: "public reply that must remain visible")

        put "/posts/#{public_reply.id}/post_type.json", params: { post_type: Post.types[:whisper] }

        aggregate_failures do
          expect(response).to be_forbidden
          expect(response.body).to include(I18n.t("invalid_whisper_access"))
          expect(public_reply.reload.post_type).to eq(Post.types[:regular])
        end
      end

      it "rejects changing an opening post to a whisper" do
        opening_post = Fabricate(:post)

        put "/posts/#{opening_post.id}/post_type.json", params: { post_type: Post.types[:whisper] }

        expect(response).to be_bad_request
        expect(opening_post.reload.post_type).to eq(Post.types[:regular])
      end

      it "rejects changing a nested topic's opening post to a small action" do
        nested_view_topic = Fabricate(:topic, user: user)
        opening_post = Fabricate(:post, topic: nested_view_topic, user: user, post_number: 1)
        Fabricate(:nested_topic, topic: nested_view_topic)
        SiteSetting.nested_replies_enabled = true

        put "/posts/#{opening_post.id}/post_type.json",
            params: {
              post_type: Post.types[:small_action],
            }

        aggregate_failures do
          expect(response).to be_bad_request
          expect(response.body).to include("post_type")
          expect(opening_post.reload.post_type).to eq(Post.types[:regular])

          sign_out
          get "/n/#{nested_view_topic.slug}/#{nested_view_topic.id}.json"

          expect(response).to be_ok
          expect(response.parsed_body.dig("op_post", "id")).to eq(opening_post.id)
        end
      end

      it "can change the post type" do
        put "/posts/#{post.id}/post_type.json", params: { post_type: 2 }

        post.reload
        expect(post.post_type).to eq(2)
      end
    end

    it "does not deliver a queued group SMTP email after the reply is converted to a whisper" do
      SiteSetting.enable_smtp = true
      SiteSetting.whispers_allowed_groups = Group::AUTO_GROUPS[:staff].to_s
      smtp_group = Fabricate(:smtp_group)
      participant = Fabricate(:user, email: "participant@test.com")
      pm_topic = Fabricate(:private_message_topic, user: user)
      TopicAllowedGroup.create!(group: smtp_group, topic: pm_topic)
      TopicAllowedUser.create!(user: participant, topic: pm_topic)
      Fabricate(:post, topic: pm_topic, user: user, raw: "the original private message")
      reply = Fabricate(:post, topic: pm_topic, user: user, raw: "internal reply content")
      PostAlerter.post_created(reply)
      job_args = Jobs::GroupSmtpEmail.jobs.last["args"].first
      expect(job_args["post_id"]).to eq(reply.id)

      sign_in(admin)
      put "/posts/#{reply.id}/post_type.json", params: { post_type: Post.types[:whisper] }
      expect(response.status).to eq(200)
      put "/posts/#{reply.id}.json", params: { post: { raw: "staff only whisper content" } }
      expect(response.status).to eq(200)
      expect(reply.reload.post_type).to eq(Post.types[:whisper])

      ActionMailer::Base.deliveries.clear
      Jobs::GroupSmtpEmail.new.execute(job_args)

      expect(ActionMailer::Base.deliveries).to be_empty
    end
  end

  describe "#rebake" do
    include_examples "action requires login", :put, "/posts/2/rebake.json"

    describe "when logged in" do
      let!(:post) { post_by_user }

      it "raises an error if the user doesn't have permission to rebake the post" do
        sign_in(user)
        put "/posts/#{post.id}/rebake.json"
        expect(response).to be_forbidden
      end

      it "can rebake the post" do
        sign_in(moderator)
        put "/posts/#{post.id}/rebake.json"
        expect(response.status).to eq(200)
      end

      it "invalidates the broken images cache" do
        sign_in(moderator)
        PostHotlinkedMedia.create!(
          url: "https://example.com/image.jpg",
          post: post,
          status: "download_failed",
        )
        put "/posts/#{post.id}/rebake.json"
        post.reload
        expect(post.post_hotlinked_media).to eq([])
      end
    end
  end
end
