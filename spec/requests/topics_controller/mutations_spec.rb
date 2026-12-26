# coding: utf-8
# frozen_string_literal: true

RSpec.describe TopicsController do
  fab!(:topic)
  fab!(:dest_topic, :topic)
  fab!(:invisible_topic) { Fabricate(:topic, visible: false) }

  fab!(:pm, :private_message_topic)

  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:user_2) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:post_author1) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:post_author2, :user)
  fab!(:post_author3, :user)
  fab!(:post_author4, :user)
  fab!(:post_author5, :user)
  fab!(:post_author6, :user)
  fab!(:moderator)
  fab!(:admin)
  fab!(:trust_level_0)
  fab!(:trust_level_1)
  fab!(:trust_level_4)

  fab!(:category)
  fab!(:tracked_category, :category)
  fab!(:shared_drafts_category, :category)
  fab!(:staff_category) do
    Fabricate(:category).tap do |staff_category|
      staff_category.set_permissions(staff: :full)
      staff_category.save!
    end
  end

  fab!(:group_user) { Fabricate(:group_user, user:) }
  fab!(:tag)

  before { SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:everyone] }

  describe "topic_header plugin outlet" do
    fab!(:another_topic) { Fabricate(:topic, title: "Another topic by me", user: post_author1) }

    before { global_setting(:load_plugins?, true) }

    it "renders the connector templates from multiple plugins" do
      get "/t/#{topic.slug}/#{topic.id}"

      expect(response.status).to eq(200)
      expect(response.body).to include("Fixture from my_plugin template 1: #{topic.title}")
      expect(response.body).to include("Fixture from my_plugin template 2: #{topic.title}")
      expect(response.body).to include("Fixture from my_plugin_2 template 1: #{topic.title}")
      expect(response.body).to include("Fixture from my_plugin_2 template 2: #{topic.title}")
      expect(response.body).not_to include("Fixture from my_plugin_3 template 1: #{topic.title}")

      get "/t/#{another_topic.slug}/#{another_topic.id}"

      expect(response.status).to eq(200)
      expect(response.body).to include("Fixture from my_plugin template 1: #{another_topic.title}")
      expect(response.body).to include("Fixture from my_plugin template 2: #{another_topic.title}")

      expect(response.body).to include(
        "Fixture from my_plugin_2 template 1: #{another_topic.title}",
      )

      expect(response.body).to include(
        "Fixture from my_plugin_2 template 2: #{another_topic.title}",
      )

      expect(response.body).not_to include(
        "Fixture from my_plugin_3 template 1: #{another_topic.title}",
      )
    end
  end

  describe "#wordpress" do
    before { sign_in(moderator) }

    fab!(:p1) { Fabricate(:post, user: moderator) }
    fab!(:p2) { Fabricate(:post, topic: p1.topic, user: moderator) }

    it "returns the JSON in the format our wordpress plugin needs" do
      SiteSetting.external_system_avatars_url = ""

      get "/t/#{p1.topic.id}/wordpress.json", params: { best: 3 }

      expect(response.status).to eq(200)
      json = response.parsed_body

      # The JSON has the data the wordpress plugin needs
      expect(json["id"]).to eq(p1.topic.id)
      expect(json["posts_count"]).to eq(2)
      expect(json["filtered_posts_count"]).to eq(2)

      # Posts
      expect(json["posts"].size).to eq(1)
      post = json["posts"][0]
      expect(post["id"]).to eq(p2.id)
      expect(post["username"]).to eq(moderator.username)
      expect(post["avatar_template"]).to eq(
        "#{Discourse.base_url_no_prefix}#{moderator.avatar_template}",
      )
      expect(post["name"]).to eq(moderator.name)
      expect(post["created_at"]).to be_present
      expect(post["cooked"]).to eq(p2.cooked)

      # Participants
      expect(json["participants"].size).to eq(1)
      participant = json["participants"][0]
      expect(participant["id"]).to eq(moderator.id)
      expect(participant["username"]).to eq(moderator.username)
      expect(participant["avatar_template"]).to eq(
        "#{Discourse.base_url_no_prefix}#{moderator.avatar_template}",
      )
    end

    it "does not error out when using invalid parameters" do
      get "/t/#{p1.topic.id}/wordpress.json", params: { topic_id: 1, best: { leet: "haxx0r" } }

      expect(response.status).to eq(400)
    end
  end

  describe "#move_posts" do
    before do
      SiteSetting.min_topic_title_length = 2
      SiteSetting.tagging_enabled = true
    end

    it "needs you to be logged in" do
      post "/t/111/move-posts.json", params: { title: "blah", post_ids: [1, 2, 3] }
      expect(response.status).to eq(403)
    end

    describe "moving to a new topic" do
      fab!(:p1) { Fabricate(:post, user: user, post_number: 1) }
      let(:p2) { Fabricate(:post, user: user, post_number: 2, topic: p1.topic) }
      let(:topic) { p1.topic }

      it "raises an error without post_ids" do
        sign_in(moderator)
        post "/t/#{topic.id}/move-posts.json", params: { title: "blah" }
        expect(response.status).to eq(400)
      end

      it "raises an error when the user doesn't have permission to move the posts" do
        sign_in(user)

        post "/t/#{topic.id}/move-posts.json", params: { title: "blah", post_ids: [p1.id, p2.id] }

        expect(response).to be_forbidden
      end

      it "raises an error when the OP is not a regular post" do
        sign_in(moderator)
        p2 =
          Fabricate(
            :post,
            user: post_author1,
            topic: topic,
            post_number: 2,
            post_type: Post.types[:whisper],
          )
        p3 = Fabricate(:post, user: post_author2, topic: topic, post_number: 3)

        post "/t/#{topic.id}/move-posts.json", params: { title: "blah", post_ids: [p2.id, p3.id] }
        expect(response.status).to eq(422)

        result = response.parsed_body

        expect(result["errors"]).to be_present
      end

      context "with success" do
        fab!(:p2) { Fabricate(:post, user: user, post_number: 2, topic: p1.topic) }

        before { sign_in(admin) }

        it "returns success" do
          expect do
            post "/t/#{topic.id}/move-posts.json",
                 params: {
                   title: "Logan is a good movie",
                   post_ids: [p2.id],
                   category_id: category.id,
                   tags: %w[foo bar],
                 }
          end.to change { Topic.count }.by(1).and change { Tag.count }.by(2)

          expect(response.status).to eq(200)

          result = response.parsed_body

          expect(result["success"]).to eq(true)

          new_topic = Topic.last
          expect(result["url"]).to eq(new_topic.relative_url)
          expect(new_topic.excerpt).to eq(p2.excerpt_for_topic)
          expect(Tag.all.pluck(:name)).to include("foo", "bar")
        end

        it "moves posts to new topic with existing tags" do
          tag1 = Fabricate(:tag, name: "existing-tag")
          tag2 = Fabricate(:tag, name: "another-tag")

          post "/t/#{topic.id}/move-posts.json",
               params: {
                 title: "Topic with tags",
                 post_ids: [p2.id],
                 category_id: category.id,
                 tag_ids: [tag1.id, tag2.id],
               }

          expect(response.status).to eq(200)
          result = response.parsed_body
          expect(result["success"]).to eq(true)

          new_topic = Topic.last
          expect(new_topic.tags).to contain_exactly(tag1, tag2)
        end

        it "duplicates post to new topic and keeps original post in place" do
          expect do
            post "/t/#{topic.id}/move-posts.json",
                 params: {
                   title: "Logan is a good movie",
                   post_ids: [p2.id],
                   freeze_original: true,
                 }
          end.to change { Topic.count }.by(1)
          expect(response.status).to eq(200)
          expect(topic.post_ids).to include(p2.id)
        end

        describe "when topic has been deleted" do
          it "still allows posts to be moved" do
            PostDestroyer.new(admin, topic.first_post, context: "Automated testing").destroy

            expect(topic.reload.deleted_at).to_not be_nil

            expect do
              post "/t/#{topic.id}/move-posts.json",
                   params: {
                     title: "Logan is a good movie",
                     post_ids: [p2.id],
                     category_id: category.id,
                   }
            end.to change { Topic.count }.by(1)

            expect(response.status).to eq(200)

            result = response.parsed_body

            expect(result["success"]).to eq(true)
            expect(result["url"]).to eq(Topic.last.relative_url)
          end
        end
      end

      it "returns JSON with a false success" do
        sign_in(moderator)
        post "/t/#{topic.id}/move-posts.json", params: { post_ids: [p2.id] }
        expect(response.status).to eq(200)
        result = response.parsed_body
        expect(result["success"]).to eq(false)
        expect(result["url"]).to be_blank
      end

      it "moves the child posts too" do
        sign_in(moderator)
        p1 = Fabricate(:post, topic: topic, user: moderator)
        p2 = Fabricate(:post, topic: topic, user: moderator, reply_to_post_number: p1.post_number)
        PostReply.create(post_id: p1.id, reply_post_id: p2.id)

        post "/t/#{topic.id}/move-posts.json",
             params: {
               title: "new topic title",
               post_ids: [p1.id],
               reply_post_ids: [p1.id],
             }
        expect(response.status).to eq(200)

        p1.reload
        p2.reload

        new_topic_id = response.parsed_body["url"].split("/").last.to_i
        new_topic = Topic.find(new_topic_id)
        expect(p1.topic.id).to eq(new_topic.id)
        expect(p2.topic.id).to eq(new_topic.id)
        expect(p2.reply_to_post_number).to eq(p1.post_number)
      end
    end

    it "rejects a split when a reply it includes would make a whisper the first post" do
      SiteSetting.whispers_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"
      question = Fabricate(:post, user: post_author1, created_at: 3.hours.ago)
      topic = question.topic
      whisper =
        Fabricate(
          :post,
          user: admin,
          topic:,
          post_type: Post.types[:whisper],
          created_at: 2.hours.ago,
        )
      reply = Fabricate(:post, topic:, created_at: 1.hour.ago)
      PostReply.create!(post: question, reply: whisper)
      sign_in(trust_level_4)

      post "/t/#{topic.id}/move-posts.json",
           params: {
             title: "A topic split from another",
             post_ids: [reply.id],
             reply_post_ids: [question.id],
           }

      expect(response.status).to eq(422)
      expect(response.parsed_body["errors"]).to eq([I18n.t("move_posts.first_post_is_whisper")])
      expect(whisper.reload.topic).to eq(topic)
    end

    describe "moving posts as a group moderator" do
      fab!(:category_moderation_group) do
        Fabricate(:category_moderation_group, category:, group: group_user.group)
      end
      fab!(:topic) { Fabricate(:topic, category: category, user: post_author1) }
      fab!(:p1) { Fabricate(:post, user: user, post_number: 1, topic: topic) }
      fab!(:p2) { Fabricate(:post, user: user, post_number: 2, topic: topic) }

      before do
        sign_in(user)
        SiteSetting.enable_category_group_moderation = true
      end

      context "when the destination category requires approval" do
        fab!(:approval_category, :category)
        fab!(:approval_topic) { Fabricate(:topic, category: approval_category) }

        it "refuses to split posts into a new topic when topics require approval" do
          approval_category.category_setting.update!(topic_posting_review_mode: :everyone)

          expect do
            post "/t/#{topic.id}/move-posts.json",
                 params: {
                   title: "Logan is a good movie",
                   post_ids: [p2.id],
                   category_id: approval_category.id,
                 }
          end.not_to change { Topic.count }

          expect(response).to be_forbidden
        end

        it "refuses to split several posts into a new topic when replies require approval" do
          approval_category.category_setting.update!(reply_posting_review_mode: :everyone)
          p3 = Fabricate(:post, user: user, topic: topic)

          expect do
            post "/t/#{topic.id}/move-posts.json",
                 params: {
                   title: "Logan is a good movie",
                   post_ids: [p2.id, p3.id],
                   category_id: approval_category.id,
                 }
          end.not_to change { Topic.count }

          expect(response).to be_forbidden
        end

        it "refuses to move posts into an existing topic when replies require approval" do
          approval_category.category_setting.update!(reply_posting_review_mode: :everyone)

          post "/t/#{topic.id}/move-posts.json",
               params: {
                 post_ids: [p2.id],
                 destination_topic_id: approval_topic.id,
               }

          expect(response).to be_forbidden
          expect(p2.reload.topic_id).to eq(topic.id)
        end

        it "allows moving posts within the moderated category" do
          category.category_setting.update!(
            topic_posting_review_mode: :everyone,
            reply_posting_review_mode: :everyone,
          )

          post "/t/#{topic.id}/move-posts.json",
               params: {
                 title: "Logan is a good movie",
                 post_ids: [p2.id],
                 category_id: category.id,
               }

          expect(response.status).to eq(200)
        end
      end

      context "with a new topic destination" do
        it "moves the posts" do
          expect do
            post "/t/#{topic.id}/move-posts.json",
                 params: {
                   title: "Logan is a good movie",
                   post_ids: [p2.id],
                   category_id: category.id,
                 }
          end.to change { Topic.count }.by(1)

          expect(response.status).to eq(200)
          result = response.parsed_body
          expect(result["success"]).to eq(true)
          expect(result["url"]).to eq(Topic.last.relative_url)
        end

        it "rejects private destination parameters and posts outside the moderated category" do
          post "/t/#{topic.id}/move-posts.json",
               params: {
                 title: "Logan is a good movie",
                 post_ids: [p2.id],
                 category_id: staff_category.id,
               }

          expect(response).to be_forbidden

          post "/t/#{topic.id}/move-posts.json",
               params: {
                 title: "Logan is a good movie",
                 post_ids: [p2.id],
                 category_id: staff_category.id,
                 destination_topic_id: dest_topic.id,
               }

          expect(response).to be_forbidden
          expect(response.parsed_body["errors"]).to be_present
          expect(p2.reload.topic_id).to eq(topic.id)

          post "/t/#{topic.id}/move-posts.json",
               params: {
                 title: "Logan is a good movie",
                 post_ids: [p2.id],
                 category_id: staff_category.id,
                 archetype: Archetype.default,
               }

          expect(response).to be_forbidden
          expect(response.parsed_body["errors"]).to be_present
          expect(p2.reload.topic_id).to eq(topic.id)

          topic.update!(category: nil)

          post "/t/#{topic.id}/move-posts.json", params: { title: "blah", post_ids: [p1.id, p2.id] }

          expect(response).to be_forbidden
        end

        it "ignores unrelated post IDs without exposing their reviewables" do
          restricted_category =
            Fabricate(:private_category, group: Fabricate(:group), user: post_author1)
          restricted_topic = Fabricate(:topic, category: restricted_category, user: post_author1)
          restricted_post = Fabricate(:post, topic: restricted_topic, user: post_author1)
          restricted_reviewable =
            Fabricate(
              :reviewable_flagged_post,
              target: restricted_post,
              target_created_by: restricted_post.user,
              topic: restricted_topic,
              category: restricted_category,
            )

          expect(Reviewable.list_for(user, preload: false)).not_to include(restricted_reviewable)

          post "/t/#{topic.id}/move-posts.json",
               params: {
                 title: "Logan is a good movie",
                 post_ids: [p2.id, restricted_post.id],
                 category_id: category.id,
               }

          aggregate_failures do
            expect(response.status).to eq(200)
            expect(response.parsed_body["success"]).to eq(true)
            expect(restricted_reviewable.reload).to have_attributes(
              topic_id: restricted_topic.id,
              category_id: restricted_category.id,
            )
            expect(Reviewable.list_for(user, preload: false)).not_to include(restricted_reviewable)
          end
        end
      end

      context "with an existing topic destination" do
        it "moves the posts" do
          post "/t/#{topic.id}/move-posts.json",
               params: {
                 post_ids: [p2.id],
                 destination_topic_id: dest_topic.id,
               }

          expect(response.status).to eq(200)
          expect(response.parsed_body).to eq("success" => true, "url" => dest_topic.relative_url)
          expect(p2.reload.topic_id).to eq(dest_topic.id)
        end

        it "rejects private destinations and sources outside the moderated category" do
          dest_topic.update!(category: staff_category)

          post "/t/#{topic.id}/move-posts.json",
               params: {
                 post_ids: [p2.id],
                 destination_topic_id: dest_topic.id,
               }

          expect(response).to be_forbidden
          expect(response.parsed_body["errors"]).to be_present
          expect(p2.reload.topic_id).to eq(topic.id)
          expect(topic.reload.deleted_at).to be_nil

          dest_topic.update!(category: nil)
          topic.update!(category: nil)

          post "/t/#{topic.id}/move-posts.json",
               params: {
                 post_ids: [p1.id, p2.id],
                 destination_topic_id: dest_topic.id,
               }

          expect(response).to be_forbidden
        end

        it "moves posts in chronological order" do
          p1.update!(created_at: dest_topic.created_at - 1.hour)

          post "/t/#{topic.id}/move-posts.json",
               params: {
                 post_ids: [p1.id],
                 destination_topic_id: dest_topic.id,
                 chronological_order: "true",
               }

          expect(response.status).to eq(200)
          result = response.parsed_body
          expect(result["success"]).to eq(true)
          expect(result["url"]).to be_present
        end
      end
    end

    describe "moving posts as a TL4 user who can only read the source category" do
      fab!(:read_only_group, :group)
      fab!(:private_category) do
        Fabricate(
          :private_category,
          group: read_only_group,
          user: post_author1,
          permission_type: CategoryGroup.permission_types[:readonly],
        )
      end
      fab!(:private_topic) { Fabricate(:topic, category: private_category, user: post_author1) }
      fab!(:private_post) { Fabricate(:post, topic: private_topic, user: post_author2) }

      before do
        GroupUser.create!(group: read_only_group, user: trust_level_4)
        sign_in(trust_level_4)
      end

      it "does not allow posts to be moved into new or existing public topics" do
        post "/t/#{private_topic.id}/move-posts.json",
             params: {
               title: "Leaked private topic content",
               post_ids: [private_post.id],
               category_id: category.id,
             }

        expect(response).to be_forbidden
        expect(private_post.reload.topic_id).to eq(private_topic.id)

        post "/t/#{private_topic.id}/move-posts.json",
             params: {
               post_ids: [private_post.id],
               destination_topic_id: dest_topic.id,
             }

        expect(response).to be_forbidden
        expect(private_post.reload.topic_id).to eq(private_topic.id)
      end
    end

    describe "moving to an existing topic" do
      before { sign_in(moderator) }

      fab!(:p1) { Fabricate(:post, user: moderator) }
      fab!(:topic) { p1.topic }
      fab!(:p2) { Fabricate(:post, user: moderator, topic: topic) }

      context "with success" do
        it "moves the post and emits the merge event" do
          events =
            DiscourseEvent.track_events do
              post "/t/#{topic.id}/move-posts.json",
                   params: {
                     post_ids: [p2.id],
                     destination_topic_id: dest_topic.id,
                   }
            end

          expect(response.status).to eq(200)
          expect(response.parsed_body).to eq("success" => true, "url" => dest_topic.relative_url)
          expect(p2.reload.topic_id).to eq(dest_topic.id)
          event = events.find { |event| event[:event_name] == :topic_merged }
          expect(event).to be_present
          expect(event[:params]).to eq([topic, dest_topic])
        end

        describe "moving a post to a restricted topic" do
          fab!(:post_author) { Fabricate(:user, last_seen_at: 1.minute.ago) }
          fab!(:source_topic) { Fabricate(:topic, user: post_author) }
          fab!(:source_post) { Fabricate(:post, topic: source_topic, user: post_author) }
          fab!(:restricted_destination_category) do
            Fabricate(:private_category, group: Group[:staff], user: post_author1)
          end
          fab!(:restricted_destination_topic) do
            Fabricate(
              :topic,
              category: restricted_destination_category,
              title: "Restricted destination",
              user: admin,
            )
          end

          it "does not publish the restricted destination title to the post author" do
            expect(post_author.guardian.can_see?(restricted_destination_topic)).to eq(false)

            messages =
              MessageBus.track_publish("/notification/#{post_author.id}") do
                Jobs.with_immediate_jobs do
                  post "/t/#{source_topic.id}/move-posts.json",
                       params: {
                         post_ids: [source_post.id],
                         destination_topic_id: restricted_destination_topic.id,
                       }
                end
              end

            expect(response.status).to eq(200)
            expect(response.parsed_body["success"]).to eq(true)
            expect(messages.map { |message| message.data.to_json }.join).not_to include(
              restricted_destination_topic.title,
            )
          end
        end

        describe "moving a post to a topic in a read-restricted category" do
          fab!(:reader) { Fabricate(:user, refresh_auto_groups: true) }
          fab!(:source_topic) { Fabricate(:topic, user: post_author1) }
          fab!(:source_op) { Fabricate(:post, topic: source_topic, user: post_author1) }
          fab!(:source_reply) { Fabricate(:post, topic: source_topic, user: post_author1) }
          fab!(:restricted_category) do
            Fabricate(:private_category, group: Group[:staff], user: post_author1)
          end
          fab!(:restricted_destination_topic) do
            Fabricate(
              :topic,
              category: restricted_category,
              title: "Top secret destination title",
              user: admin,
            )
          end

          it "does not disclose the restricted destination title in the source topic move notice" do
            expect(reader.guardian.can_see?(source_topic)).to eq(true)
            expect(reader.guardian.can_see?(restricted_destination_topic)).to eq(false)

            post "/t/#{source_topic.id}/move-posts.json",
                 params: {
                   post_ids: [source_reply.id],
                   destination_topic_id: restricted_destination_topic.id,
                 }

            expect(response.status).to eq(200)
            expect(response.parsed_body["success"]).to eq(true)

            sign_in(reader)
            get "/t/#{source_topic.id}.json"
            expect(response.status).to eq(200)

            posts = response.parsed_body["post_stream"]["posts"]
            move_notice = posts.find { |p| p["action_code"] == "split_topic" }
            expect(move_notice).to be_present
            expect(posts.map { |p| p["cooked"] }.join(" ")).not_to include(
              restricted_destination_topic.title,
            )
          end
        end

        it "duplicates post to topic and keeps original post in place" do
          expect do
            post "/t/#{topic.id}/move-posts.json",
                 params: {
                   post_ids: [p2.id],
                   destination_topic_id: dest_topic.id,
                   freeze_original: true,
                 }
          end.to change { dest_topic.posts.count }.by(1)
          expect(response.status).to eq(200)
          expect(topic.post_ids).to include(p2.id)
          expect(dest_topic.posts.find_by(raw: p2.raw)).to be_present
        end
      end

      context "with failure" do
        fab!(:p2) { Fabricate(:post, user: moderator) }
        it "returns JSON with a false success" do
          post "/t/#{topic.id}/move-posts.json", params: { post_ids: [p2.id] }

          expect(response.status).to eq(200)
          result = response.parsed_body
          expect(result["success"]).to eq(false)
          expect(result["url"]).to be_blank
        end

        it "returns plugin validation error" do
          # stub here is to simulate validation added by plugin which would be triggered when post is moved
          PostCreator.any_instance.stubs(:skip_validations?).returns(false)

          p1.update_columns(raw: "i", cooked: "")
          post "/t/#{topic.id}/move-posts.json",
               params: {
                 post_ids: [p1.id],
                 destination_topic_id: dest_topic.id,
               }

          expect(response.status).to eq(422)
          result = response.parsed_body
          expect(result["errors"]).to eq(
            [
              "Body is too short (minimum is 5 characters) and Body seems unclear, is it a complete sentence?",
            ],
          )
        end
      end

      it "moves posts in chronological order" do
        p1.update!(created_at: dest_topic.created_at - 1.hour)

        post "/t/#{topic.id}/move-posts.json",
             params: {
               post_ids: [p1.id],
               destination_topic_id: dest_topic.id,
               chronological_order: "true",
             }

        expect(response.status).to eq(200)
        result = response.parsed_body
        expect(result["success"]).to eq(true)
        expect(result["url"]).to be_present
      end
    end

    describe "moving to an existing topic with read-only destination permissions as TL4" do
      fab!(:readonly_category) do
        Fabricate(:category, user: post_author1).tap do |category|
          category.set_permissions(everyone: :readonly, staff: :full)
          category.save!
        end
      end
      fab!(:restricted_write_category) do
        Fabricate(:category, user: post_author1).tap do |category|
          category.set_permissions(group_user.group => :full, :everyone => :readonly)
          category.save!
        end
      end
      fab!(:source_topic) { Fabricate(:topic, user: post_author1) }
      fab!(:source_post) { Fabricate(:post, topic: source_topic, user: trust_level_4) }
      fab!(:dest_topic_in_readonly) do
        Fabricate(:topic, category: readonly_category, user: post_author1)
      end
      fab!(:dest_topic_restricted) do
        Fabricate(:topic, category: restricted_write_category, user: post_author1)
      end

      before { sign_in(trust_level_4) }

      it "rejects read-only destinations with staff or group write permissions" do
        post "/t/#{source_topic.id}/move-posts.json",
             params: {
               post_ids: [source_post.id],
               destination_topic_id: dest_topic_in_readonly.id,
             }

        expect(response).to be_forbidden
        expect(source_post.reload.topic_id).to eq(source_topic.id)

        post "/t/#{source_topic.id}/move-posts.json",
             params: {
               post_ids: [source_post.id],
               destination_topic_id: dest_topic_restricted.id,
             }

        expect(response).to be_forbidden
        expect(source_post.reload.topic_id).to eq(source_topic.id)
      end
    end

    describe "moving to a new message" do
      fab!(:message) { pm }
      fab!(:p1) { Fabricate(:post, user: user, post_number: 1, topic: message) }
      fab!(:p2) { Fabricate(:post, user: user, post_number: 2, topic: message) }

      it "raises an error without post_ids" do
        sign_in(moderator)
        post "/t/#{message.id}/move-posts.json",
             params: {
               title: "blah",
               archetype: "private_message",
             }
        expect(response.status).to eq(400)
      end

      it "raises an error when the user doesn't have permission to move the posts" do
        sign_in(trust_level_4)

        post "/t/#{message.id}/move-posts.json",
             params: {
               title: "blah",
               post_ids: [p1.id, p2.id],
               archetype: "private_message",
             }

        expect(response.status).to eq(403)
        result = response.parsed_body
        expect(result["errors"]).to be_present
      end

      context "with success" do
        before { sign_in(admin) }

        it "returns success" do
          SiteSetting.pm_tags_allowed_for_groups = "1|2|3"

          expect do
            post "/t/#{message.id}/move-posts.json",
                 params: {
                   title: "Logan is a good movie",
                   post_ids: [p2.id],
                   archetype: "private_message",
                   tags: %w[foo bar],
                 }
          end.to change { Topic.count }.by(1).and change { Tag.count }.by(2)

          expect(response.status).to eq(200)

          result = response.parsed_body

          expect(result["success"]).to eq(true)
          expect(result["url"]).to eq(Topic.last.relative_url)
          expect(Tag.all.pluck(:name)).to include("foo", "bar")
        end

        describe "when message has been deleted" do
          it "still allows posts to be moved" do
            PostDestroyer.new(admin, message.first_post).destroy

            expect(message.reload.deleted_at).to_not be_nil

            expect do
              post "/t/#{message.id}/move-posts.json",
                   params: {
                     title: "Logan is a good movie",
                     post_ids: [p2.id],
                     archetype: "private_message",
                   }
            end.to change { Topic.count }.by(1)

            expect(response.status).to eq(200)

            result = response.parsed_body

            expect(result["success"]).to eq(true)
            expect(result["url"]).to eq(Topic.last.relative_url)
          end
        end
      end

      context "with failure" do
        it "returns JSON with a false success" do
          sign_in(admin)
          post "/t/#{message.id}/move-posts.json",
               params: {
                 post_ids: [p2.id],
                 archetype: "private_message",
               }
          expect(response.status).to eq(200)
          result = response.parsed_body
          expect(result["success"]).to eq(false)
          expect(result["url"]).to be_blank
        end
      end
    end

    describe "moving to an existing message" do
      before { sign_in(admin) }

      fab!(:evil_trout)
      fab!(:message) { pm }
      fab!(:p2) { Fabricate(:post, user: evil_trout, post_number: 2, topic: message) }

      fab!(:dest_message) do
        Fabricate(
          :private_message_topic,
          user: trust_level_4,
          topic_allowed_users: [Fabricate.build(:topic_allowed_user, user: evil_trout)],
        )
      end

      context "with success" do
        it "returns success" do
          post "/t/#{message.id}/move-posts.json",
               params: {
                 post_ids: [p2.id],
                 destination_topic_id: dest_message.id,
                 archetype: "private_message",
               }

          expect(response.status).to eq(200)
          result = response.parsed_body
          expect(result["success"]).to eq(true)
          expect(result["url"]).to be_present
        end
      end

      context "with failure" do
        it "returns JSON with a false success" do
          post "/t/#{message.id}/move-posts.json",
               params: {
                 post_ids: [p2.id],
                 archetype: "private_message",
               }

          expect(response.status).to eq(200)
          result = response.parsed_body
          expect(result["success"]).to eq(false)
          expect(result["url"]).to be_blank
        end
      end

      it "moves posts in chronological order" do
        p2.update!(created_at: dest_message.created_at - 1.hour)

        post "/t/#{message.id}/move-posts.json",
             params: {
               post_ids: [p2.id],
               destination_topic_id: dest_message.id,
               archetype: "private_message",
               chronological_order: "true",
             }

        expect(response.status).to eq(200)
        result = response.parsed_body
        expect(result["success"]).to eq(true)
        expect(result["url"]).to be_present
      end
    end
  end

  describe "#merge_topic" do
    it "needs you to be logged in" do
      post "/t/111/merge-topic.json", params: { destination_topic_id: 345 }
      expect(response.status).to eq(403)
    end

    describe "merging into another topic" do
      fab!(:p1) { Fabricate(:post, user: user) }
      fab!(:topic) { p1.topic }

      it "requires a destination before merging all posts" do
        sign_in(moderator)
        post "/t/#{topic.id}/merge-topic.json"
        expect(response.status).to eq(400)

        post "/t/#{topic.id}/merge-topic.json", params: { destination_topic_id: dest_topic.id }

        expect(response.status).to eq(200)
        result = response.parsed_body
        expect(result["success"]).to eq(true)
        expect(result["url"]).to be_present
      end

      it "raises an error when the user doesn't have permission to merge" do
        sign_in(user)
        post "/t/111/merge-topic.json", params: { destination_topic_id: 345 }
        expect(response).to be_forbidden
      end

      it "rejects a chronological merge that would make a whisper the first post" do
        dest_post = Fabricate(:post, topic: dest_topic)
        p1.update_columns(
          created_at: dest_post.created_at - 1.hour,
          post_type: Post.types[:whisper],
        )
        sign_in(moderator)

        post "/t/#{topic.id}/merge-topic.json",
             params: {
               destination_topic_id: dest_topic.id,
               chronological_order: "true",
             }

        expect(response.status).to eq(422)
        expect(dest_topic.first_post).to eq(dest_post)
      end

      it "moves posts in chronological order" do
        p1.update!(created_at: dest_topic.created_at - 1.hour)

        sign_in(moderator)
        post "/t/#{topic.id}/merge-topic.json",
             params: {
               destination_topic_id: dest_topic.id,
               chronological_order: "true",
             }

        expect(response.status).to eq(200)
        result = response.parsed_body
        expect(result["success"]).to eq(true)
        expect(result["url"]).to be_present
      end
    end

    describe "merging into another topic as a group moderator" do
      fab!(:category_moderation_group) do
        Fabricate(:category_moderation_group, category:, group: group_user.group)
      end
      fab!(:topic) { Fabricate(:topic, category: category, user: post_author1) }
      fab!(:p1) { Fabricate(:post, user: post_author1, post_number: 1, topic: topic) }
      fab!(:p2) { Fabricate(:post, user: post_author2, post_number: 2, topic: topic) }

      before do
        sign_in(user)
        SiteSetting.enable_category_group_moderation = true
      end

      it "moves the posts" do
        post "/t/#{topic.id}/merge-topic.json", params: { destination_topic_id: dest_topic.id }

        expect(response.status).to eq(200)
        expect(response.parsed_body).to eq("success" => true, "url" => dest_topic.relative_url)
        expect(p2.reload.topic_id).to eq(dest_topic.id)
      end

      it "rejects private destinations and sources outside the moderated category" do
        dest_topic.update!(category: staff_category)

        post "/t/#{topic.id}/merge-topic.json", params: { destination_topic_id: dest_topic.id }

        expect(response).to be_forbidden
        expect(response.parsed_body["errors"]).to be_present
        expect(p2.reload.topic_id).to eq(topic.id)
        expect(topic.reload.deleted_at).to be_nil

        dest_topic.update!(category: nil)
        topic.update!(category: nil)

        post "/t/#{topic.id}/merge-topic.json", params: { destination_topic_id: dest_topic.id }

        expect(response).to be_forbidden
      end

      it "moves posts in chronological order" do
        p1.update!(created_at: dest_topic.created_at - 1.hour)
        p2.update!(created_at: dest_topic.created_at - 30.minutes)

        post "/t/#{topic.id}/merge-topic.json",
             params: {
               destination_topic_id: dest_topic.id,
               chronological_order: "true",
             }

        expect(response.status).to eq(200)
        result = response.parsed_body
        expect(result["success"]).to eq(true)
        expect(result["url"]).to be_present
      end
    end

    describe "merging into another message" do
      fab!(:message) do
        Fabricate(:private_message_topic, user: user, recipient: user_2).tap do |topic|
          topic.topic_allowed_users.create!(user: moderator)
        end
      end
      fab!(:p1) { Fabricate(:post, topic: message, user: trust_level_4) }
      fab!(:p2) do
        Fabricate(:post, topic: message, reply_to_post_number: p1.post_number, user: user)
      end

      fab!(:dest_message) do
        Fabricate(
          :private_message_topic,
          user: trust_level_4,
          topic_allowed_users: [Fabricate.build(:topic_allowed_user, user: moderator)],
        )
      end

      it "requires a destination before merging all message posts" do
        sign_in(moderator)
        post "/t/#{message.id}/merge-topic.json", params: { archetype: "private_message" }
        expect(response.status).to eq(400)

        post "/t/#{message.id}/merge-topic.json",
             params: {
               destination_topic_id: dest_message.id,
               archetype: "private_message",
             }

        expect(response.status).to eq(200)
        result = response.parsed_body
        expect(result["success"]).to eq(true)
        expect(result["url"]).to be_present
      end

      it "raises an error when the user doesn't have permission to merge" do
        sign_in(trust_level_4)
        post "/t/#{message.id}/merge-topic.json",
             params: {
               destination_topic_id: 345,
               archetype: "private_message",
             }
        expect(response).to be_forbidden
      end

      it "rejects merging or moving posts from a private message the moderator cannot see" do
        hidden_pm = Fabricate(:private_message_topic, user: user, recipient: user_2)
        hidden_post = Fabricate(:post, topic: hidden_pm, user: user)
        sign_in(moderator)

        expect do
          post "/t/#{hidden_pm.id}/merge-topic.json",
               params: {
                 destination_topic_id: dest_message.id,
                 archetype: "private_message",
                 freeze_original: "true",
               }
        end.not_to change { dest_message.posts.count }

        expect(response).to be_forbidden

        expect do
          post "/t/#{hidden_pm.id}/move-posts.json",
               params: {
                 post_ids: [hidden_post.id],
                 destination_topic_id: dest_message.id,
                 archetype: "private_message",
                 freeze_original: "true",
               }
        end.not_to change { dest_message.posts.count }

        expect(response).to be_forbidden
      end

      it "rejects merging posts from a restricted category the moderator cannot see" do
        admin_only_category =
          Fabricate(:category).tap do |c|
            c.set_permissions(admins: :full)
            c.save!
          end
        admin_topic = Fabricate(:topic, category: admin_only_category, user: admin)
        Fabricate(:post, topic: admin_topic, user: admin)
        sign_in(moderator)

        expect do
          post "/t/#{admin_topic.id}/merge-topic.json",
               params: {
                 destination_topic_id: dest_topic.id,
                 freeze_original: "true",
               }
        end.not_to change { dest_topic.posts.count }

        expect(response).to be_forbidden
      end

      it "moves posts in chronological order" do
        p1.update!(created_at: dest_message.created_at - 1.hour)
        p2.update!(created_at: dest_message.created_at - 30.minutes)

        sign_in(moderator)
        post "/t/#{message.id}/merge-topic.json",
             params: {
               destination_topic_id: dest_message.id,
               archetype: "private_message",
               chronological_order: "true",
             }

        expect(response.status).to eq(200)
        result = response.parsed_body
        expect(result["success"]).to eq(true)
        expect(result["url"]).to be_present
      end
    end

    describe "error handling" do
      fab!(:p1) { Fabricate(:post, user: user) }
      fab!(:topic) { p1.topic }

      it "returns a JSON error when move_posts raises RecordInvalid" do
        sign_in(moderator)

        Topic
          .any_instance
          .stubs(:move_posts)
          .raises(
            ActiveRecord::RecordInvalid.new(
              Post.new.tap { |p| p.errors.add(:base, "Something went wrong") },
            ),
          )

        post "/t/#{topic.id}/merge-topic.json", params: { destination_topic_id: dest_topic.id }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to be_present
      end
    end
  end

  describe "#change_post_owners" do
    it "needs you to be logged in" do
      post "/t/111/change-owner.json", params: { username: "user_a", post_ids: [1, 2, 3] }
      expect(response).to be_forbidden
    end

    describe "forbidden to trust_level_4s" do
      before { sign_in(trust_level_4) }

      it "correctly denies" do
        post "/t/111/change-owner.json",
             params: {
               topic_id: 111,
               username: "user_a",
               post_ids: [1, 2, 3],
             }
        expect(response).to be_forbidden
      end
    end

    describe "changing ownership" do
      fab!(:user_a, :user)
      fab!(:p1) { Fabricate(:post, user: post_author1, topic: topic) }
      fab!(:p2) { Fabricate(:post, user: post_author2, topic: topic) }

      describe "moderator signed in" do
        let!(:editor) { sign_in(moderator) }

        it "requires moderators_change_post_ownership for moderators" do
          SiteSetting.moderators_change_post_ownership = false

          post "/t/#{topic.id}/change-owner.json",
               params: {
                 username: user_a.username_lower,
                 post_ids: [p1.id],
               }
          expect(response.status).to eq(403)

          SiteSetting.moderators_change_post_ownership = true

          post "/t/#{topic.id}/change-owner.json",
               params: {
                 username: user_a.username_lower,
                 post_ids: [p1.id],
               }
          expect(response.status).to eq(200)
          expect(p1.reload.user).to eq(user_a)
        end
      end

      describe "admin signed in" do
        let!(:editor) { sign_in(admin) }

        it "requires ownership parameters before changing the topic and selected posts" do
          [{ post_ids: [1, 2, 3] }, { username: "user_a" }].each do |params|
            post "/t/111/change-owner.json", params: params
            expect(response.status).to eq(400)
          end

          post "/t/#{topic.id}/change-owner.json",
               params: {
                 username: user_a.username_lower,
                 post_ids: [p1.id, p2.id],
               }

          expect(response.status).to eq(200)
          expect(topic.reload.user).to eq(user_a)
          expect(p1.reload.user).to eq(user_a)
          expect(p2.reload.user).to eq(user_a)
        end

        it "changes only the selected post while transferring topic ownership" do
          post "/t/#{topic.id}/change-owner.json",
               params: {
                 username: user_a.username_lower,
                 post_ids: [p1.id],
               }

          expect(response.status).to eq(200)
          expect(topic.reload.user).to eq(user_a)
          expect(p1.reload.user).to eq(user_a)
          expect(p2.reload.user).to eq(post_author2)
        end

        it "works with deleted users" do
          deleted_user = user
          t2 = Fabricate(:topic, user: deleted_user)
          p3 = Fabricate(:post, topic: t2, user: deleted_user)

          UserDestroyer.new(editor).destroy(
            deleted_user,
            delete_posts: true,
            context: "test",
            delete_as_spammer: true,
          )

          post "/t/#{t2.id}/change-owner.json",
               params: {
                 username: user_a.username_lower,
                 post_ids: [p3.id],
               }

          expect(response.status).to eq(200)
          t2.reload
          p3.reload
          expect(t2.deleted_at).to be_nil
          expect(p3.user).to eq(user_a)
        end

        it "removes likes by new owner" do
          now = Time.zone.now
          freeze_time(now - 1.day)
          PostActionCreator.like(user_a, p1)
          p1.reload
          freeze_time(now)
          post "/t/#{topic.id}/change-owner.json",
               params: {
                 username: user_a.username_lower,
                 post_ids: [p1.id],
               }
          topic.reload
          p1.reload
          expect(response.status).to eq(200)
          expect(topic.user.username).to eq(user_a.username)
          expect(p1.user.username).to eq(user_a.username)
          expect(p1.like_count).to eq(0)
        end
      end

      describe "user in group signed in" do
        before { sign_in(user) }

        it "requires the user group to be allow listed" do
          SiteSetting.change_post_ownership_allowed_groups = ""

          post "/t/#{topic.id}/change-owner.json",
               params: {
                 username: user_a.username_lower,
                 post_ids: [p1.id],
               }
          expect(response.status).to eq(403)

          SiteSetting.change_post_ownership_allowed_groups = "#{group_user.group_id}"

          post "/t/#{topic.id}/change-owner.json",
               params: {
                 username: user_a.username_lower,
                 post_ids: [p1.id],
               }
          expect(response.status).to eq(200)
          expect(p1.reload.user).to eq(user_a)
        end
      end

      context "with API key" do
        fab!(:api_key_token) { Fabricate(:api_key, user: admin, created_by: admin).key }
        let(:api_key) { ApiKey.with_key(api_key_token).first! }

        it "requires change_owner scope to change ownership" do
          scope = ApiKeyScope.create!(resource: "topics", action: "read", api_key_id: api_key.id)

          post "/t/#{topic.id}/change-owner.json",
               params: {
                 username: user_a.username_lower,
                 post_ids: [p1.id],
               },
               headers: {
                 "HTTP_API_KEY" => api_key_token,
                 "HTTP_API_USERNAME" => api_key.user.username,
               }

          expect(response.status).to eq(403)
          expect(p1.reload.user).to eq(post_author1)

          scope.update!(action: "change_owner")
          api_key.reload

          post "/t/#{topic.id}/change-owner.json",
               params: {
                 username: user_a.username_lower,
                 post_ids: [p1.id],
               },
               headers: {
                 "HTTP_API_KEY" => api_key_token,
                 "HTTP_API_USERNAME" => api_key.user.username,
               }

          expect(response.status).to eq(200)
          expect(p1.reload.user).to eq(user_a)
        end
      end

      describe "private messages" do
        fab!(:private_category) do
          Fabricate(
            :private_category,
            group: Fabricate(:group),
            user: post_author1,
            permission_type: CategoryGroup.permission_types[:full],
          )
        end
        fab!(:private_topic) { Fabricate(:topic, category: private_category, user: post_author1) }
        fab!(:private_post) { Fabricate(:post, topic: private_topic, user: post_author1) }

        fab!(:pm_user, :user)
        fab!(:pm_topic) { Fabricate(:private_message_topic, user: pm_user, recipient: user_2) }
        fab!(:pm_post) { Fabricate(:post, topic: pm_topic, user: pm_user) }

        describe "moderator signed in" do
          before do
            SiteSetting.moderators_change_post_ownership = true
            sign_in(moderator)
          end

          it "protects private categories and messages from non-participating moderators" do
            post "/t/#{private_topic.id}/change-owner.json",
                 params: {
                   username: user_a.username,
                   post_ids: [private_post.id],
                 }
            expect(response.status).to eq(403)

            post "/t/#{pm_topic.id}/change-owner.json",
                 params: {
                   username: user_a.username,
                   post_ids: [pm_post.id],
                 }
            expect(response.status).to eq(403)
          end
        end

        describe "admin signed in" do
          before { sign_in(admin) }

          it "allows admins to change ownership in private messages and categories" do
            post "/t/#{pm_topic.id}/change-owner.json",
                 params: {
                   username: user_a.username,
                   post_ids: [pm_post.id],
                 }
            expect(response.status).to eq(200)
            expect(pm_post.reload.user).to eq(user_a)

            post "/t/#{private_topic.id}/change-owner.json",
                 params: {
                   username: user_a.username,
                   post_ids: [private_post.id],
                 }
            expect(response.status).to eq(200)
            expect(private_post.reload.user).to eq(user_a)
          end
        end

        describe "user in allowed group signed in" do
          fab!(:visible_pm_topic) do
            Fabricate(:private_message_topic, user: user, recipient: user_2)
          end
          fab!(:visible_pm_post) { Fabricate(:post, topic: visible_pm_topic, user: user) }

          before do
            SiteSetting.change_post_ownership_allowed_groups = "#{group_user.group_id}"
            sign_in(user)
          end

          it "returns 200 for visible PM" do
            post "/t/#{visible_pm_topic.id}/change-owner.json",
                 params: {
                   username: user_a.username_lower,
                   post_ids: [visible_pm_post.id],
                 }
            expect(response.status).to eq(200)
          end

          it "requires visibility even for a user in an allowed group" do
            post "/t/#{pm_topic.id}/change-owner.json",
                 params: {
                   username: user_a.username,
                   post_ids: [pm_post.id],
                 }
            expect(response.status).to eq(403)

            post "/t/#{private_topic.id}/change-owner.json",
                 params: {
                   username: user_a.username,
                   post_ids: [private_post.id],
                 }
            expect(response.status).to eq(403)
          end
        end
      end
    end
  end

  describe "#change_timestamps" do
    let!(:params) { { timestamp: Time.zone.now } }

    it "needs you to be logged in" do
      put "/t/1/change-timestamp.json", params: params
      expect(response.status).to eq(403)
    end

    describe "forbidden to trust_level_4" do
      before { sign_in(trust_level_4) }

      it "correctly denies" do
        put "/t/1/change-timestamp.json", params: params
        expect(response).to be_forbidden
      end
    end

    describe "changing timestamps" do
      before do
        freeze_time
        sign_in(moderator)
      end

      let!(:old_timestamp) { Time.zone.now }
      let!(:new_timestamp) { old_timestamp - 1.day }
      let!(:topic) { Fabricate(:topic, created_at: old_timestamp, user: post_author1) }
      let!(:p1) { Fabricate(:post, user: post_author1, topic: topic, created_at: old_timestamp) }
      let!(:p2) do
        Fabricate(:post, user: post_author2, topic: topic, created_at: old_timestamp + 1.day)
      end

      it "updates post timestamps and records the change in the staff log" do
        put "/t/1/change-timestamp.json"
        expect(response.status).to eq(400)

        put "/t/#{topic.id}/change-timestamp.json", params: { timestamp: new_timestamp.to_f }

        expect(response.status).to eq(200)
        expect(topic.reload.created_at).to eq_time(new_timestamp)
        expect(p1.reload.created_at).to eq_time(new_timestamp)
        expect(p2.reload.created_at).to eq_time(old_timestamp)

        log = UserHistory.last
        expect(log.acting_user_id).to eq(moderator.id)
        expect(log.topic_id).to eq(topic.id)
        expect(log.new_value).to eq(new_timestamp.utc.to_s)
        expect(log.previous_value).to eq(old_timestamp.utc.to_s)
      end
    end
  end

  describe "#clear_pin" do
    it "needs you to be logged in" do
      put "/t/1/clear-pin.json"
      expect(response.status).to eq(403)
    end

    context "when logged in" do
      before { sign_in(user) }

      it "fails when the user can't see the topic" do
        put "/t/#{pm.id}/clear-pin.json"
        expect(response).to be_forbidden
      end

      it "clears the topic pin" do
        expect do put "/t/#{topic.id}/clear-pin.json" end.to change {
          TopicUser.where(topic_id: topic.id, user_id: user.id).count
        }.by(1)
        expect(response.status).to eq(200)
      end
    end
  end

  describe "#status" do
    it "needs you to be logged in" do
      put "/t/1/status.json", params: { status: "visible", enabled: true }
      expect(response.status).to eq(403)
    end

    it "raises an exception if you can't change it" do
      sign_in(user)
      put "/t/#{topic.id}/status.json", params: { status: "visible", enabled: "true" }
      expect(response).to be_forbidden
    end

    describe "when logged in as a moderator" do
      before { sign_in(moderator) }

      it "requires both parameters and rejects statuses outside the allowlist" do
        put "/t/#{topic.id}/status.json", params: { enabled: true }
        expect(response.status).to eq(400)

        put "/t/#{topic.id}/status.json", params: { status: "visible" }
        expect(response.status).to eq(400)

        put "/t/#{topic.id}/status.json", params: { status: "title", enabled: "true" }
        expect(response.status).to eq(400)
      end

      it "updates the topic status" do
        closed_user_topic = Fabricate(:topic, user: user, closed: true)
        Fabricate(:topic_timer, topic: closed_user_topic, status_type: TopicTimer.types[:open])

        put "/t/#{closed_user_topic.id}/status.json", params: { status: "closed", enabled: "false" }

        expect(response.status).to eq(200)
        expect(closed_user_topic.reload.closed).to eq(false)
        expect(closed_user_topic.topic_timers).to eq([])

        body = response.parsed_body

        expect(body["topic_status_update"]).to eq(nil)
      end

      it "updates the status when enabled is truthy" do
        closed_user_topic = Fabricate(:topic, user: user, closed: false)

        put "/t/#{closed_user_topic.id}/status.json", params: { status: "closed", enabled: "t" }

        expect(response.status).to eq(200)
        expect(closed_user_topic.reload.closed).to eq(true)

        put "/t/#{closed_user_topic.id}/status.json", params: { status: "closed", enabled: "0" }

        expect(response.status).to eq(200)
        expect(closed_user_topic.reload.closed).to eq(false)

        put "/t/#{closed_user_topic.id}/status.json", params: { status: "closed", enabled: true }

        expect(response.status).to eq(200)
        expect(closed_user_topic.reload.closed).to eq(true)
      end
    end

    describe "when logged in as a group member with reviewable status" do
      fab!(:category_moderation_group) do
        Fabricate(:category_moderation_group, category:, group: group_user.group)
      end
      fab!(:topic) { Fabricate(:topic, category: category, user: post_author1) }

      before do
        sign_in(user)
        SiteSetting.enable_category_group_moderation = true
      end

      it "allows a group moderator to toggle topic statuses" do
        put "/t/#{topic.id}/status.json", params: { status: "closed", enabled: "true" }

        expect(response.status).to eq(200)
        expect(topic.reload.closed).to eq(true)
        expect(topic.posts.last.action_code).to eq("closed.enabled")

        expect do
          put "/t/#{topic.id}/status.json", params: { status: "closed", enabled: "false" }
        end.to change { topic.reload.posts.count }.by(1)

        expect(response.status).to eq(200)
        expect(topic.reload.closed).to eq(false)
        expect(topic.posts.last.action_code).to eq("closed.disabled")

        expect do
          put "/t/#{topic.id}/status.json", params: { status: "archived", enabled: "true" }
        end.to change { topic.reload.posts.count }.by(1)

        expect(response.status).to eq(200)
        expect(topic.reload.archived).to eq(true)
        expect(topic.posts.last.action_code).to eq("archived.enabled")

        put "/t/#{topic.id}/status.json", params: { status: "archived", enabled: "false" }

        expect(response.status).to eq(200)
        expect(topic.reload.archived).to eq(false)
        expect(topic.posts.last.action_code).to eq("archived.disabled")

        put "/t/#{topic.id}/status.json",
            params: {
              status: "pinned",
              enabled: "true",
              until: 2.weeks.from_now,
            }

        expect(response.status).to eq(200)
        expect(topic.reload.pinned_at).to_not eq(nil)

        put "/t/#{topic.id}/status.json", params: { status: "pinned", enabled: "false" }

        expect(response.status).to eq(200)
        expect(topic.reload.pinned_at).to eq(nil)

        put "/t/#{topic.id}/status.json", params: { status: "visible", enabled: "false" }

        expect(response.status).to eq(200)
        expect(topic.reload.visible).to eq(false)
        expect(topic.reload.visibility_reason_id).to eq(
          Topic.visibility_reasons[:manually_unlisted],
        )
        expect(topic.posts.last.action_code).to eq("visible.disabled")

        put "/t/#{topic.id}/status.json", params: { status: "visible", enabled: "true" }

        expect(response.status).to eq(200)
        expect(topic.reload.visible).to eq(true)
        expect(topic.reload.visibility_reason_id).to eq(
          Topic.visibility_reasons[:manually_relisted],
        )
        expect(topic.posts.last.action_code).to eq("visible.enabled")
      end
    end

    describe "when logged in as TL4 user" do
      fab!(:staff_topic) { Fabricate(:topic, category: staff_category, user: user) }

      before { sign_in(trust_level_4) }

      it "requires TL4 topic visibility and rejects private messages before closing a visible topic" do
        put "/t/#{staff_topic.id}/status.json", params: { status: "closed", enabled: "true" }
        expect(response.status).to eq(403)
        expect(staff_topic.reload.closed).to eq(false)

        put "/t/#{staff_topic.id}/status.json", params: { status: "archived", enabled: "true" }
        expect(response.status).to eq(403)
        expect(staff_topic.reload.archived).to eq(false)

        put "/t/#{staff_topic.id}/status.json", params: { status: "pinned", enabled: "true" }
        expect(response.status).to eq(403)
        expect(staff_topic.reload.pinned_at).to eq(nil)

        put "/t/#{staff_topic.id}/status.json", params: { status: "visible", enabled: "false" }
        expect(response.status).to eq(403)
        expect(staff_topic.reload.visible).to eq(true)

        put "/t/#{pm.id}/status.json", params: { status: "closed", enabled: "true" }
        expect(response.status).to eq(403)
        expect(pm.reload.closed).to eq(false)

        put "/t/#{topic.id}/status.json", params: { status: "closed", enabled: "true" }
        expect(response.status).to eq(200)
        expect(topic.reload.closed).to eq(true)
      end
    end

    context "with API key" do
      fab!(:api_key_token) { Fabricate(:api_key, user: moderator, created_by: moderator).key }
      let(:api_key) { ApiKey.with_key(api_key_token).first! }

      context "when key scope has restricted params" do
        before do
          ApiKeyScope.create(
            resource: "topics",
            action: "update",
            api_key_id: api_key.id,
            allowed_parameters: {
              "category_id" => ["#{topic.category_id}"],
            },
          )
        end

        it "requires a permitted category parameter to update topic status" do
          put "/t/#{topic.id}/status.json",
              params: {
                status: "closed",
                enabled: "true",
                category_id: tracked_category.id,
              },
              headers: {
                "HTTP_API_KEY" => api_key_token,
                "HTTP_API_USERNAME" => api_key.user.username,
              }

          expect(response.status).to eq(403)
          expect(response.body).to include(I18n.t("invalid_access"))
          expect(topic.reload.closed).to eq(false)

          put "/t/#{topic.id}/status.json",
              params: {
                status: "closed",
                enabled: "true",
              },
              headers: {
                "HTTP_API_KEY" => api_key_token,
                "HTTP_API_USERNAME" => api_key.user.username,
              }

          expect(response.status).to eq(403)
          expect(response.body).to include(I18n.t("invalid_access"))
          expect(topic.reload.closed).to eq(false)

          put "/t/#{topic.id}/status.json",
              params: {
                status: "closed",
                enabled: "true",
                category_id: topic.category_id,
              },
              headers: {
                "HTTP_API_KEY" => api_key_token,
                "HTTP_API_USERNAME" => api_key.user.username,
              }

          expect(response.status).to eq(200)
          expect(topic.reload.closed).to eq(true)
        end
      end

      context "when key scope has no param restrictions" do
        before do
          ApiKeyScope.create(
            resource: "topics",
            action: "update",
            api_key_id: api_key.id,
            allowed_parameters: {
            },
          )
        end

        it "updates topic status" do
          put "/t/#{topic.id}/status.json",
              params: {
                status: "closed",
                enabled: "true",
              },
              headers: {
                "HTTP_API_KEY" => api_key_token,
                "HTTP_API_USERNAME" => api_key.user.username,
              }

          expect(response.status).to eq(200)
          expect(topic.reload.closed).to eq(true)
        end
      end
    end
  end

  describe "#destroy_timings" do
    it "needs you to be logged in" do
      delete "/t/1/timings.json"
      expect(response.status).to eq(403)
    end

    it "does not delete timings for a topic the user cannot see" do
      private_category = Fabricate(:private_category, group: Fabricate(:group), user: post_author1)
      private_topic = Fabricate(:topic, category: private_category, user: post_author1)
      private_post = Fabricate(:post, topic: private_topic, user: post_author1)
      PostTiming.create!(
        topic: private_topic,
        user: user,
        post_number: private_post.post_number,
        msecs: 1000,
      )
      TopicUser.create!(topic: private_topic, user: user)

      sign_in(user)
      delete "/t/#{private_topic.id}/timings.json"

      aggregate_failures do
        expect(response.status).to eq(404)
        expect(response.parsed_body["error_type"]).to eq("not_found")
        expect(PostTiming.where(topic: private_topic, user: user)).to exist
        expect(TopicUser.where(topic: private_topic, user: user)).to exist
      end
    end

    def topic_user_post_timings_count(user, topic)
      [TopicUser, PostTiming].map { |klass| klass.where(user: user, topic: topic).count }
    end

    it "retains topic timing while removing only the last post" do
      freeze_time

      post1 = create_post
      user = post1.user

      topic = post1.topic

      post2 = create_post(topic_id: topic.id)

      PostTiming.create!(topic: topic, user: user, post_number: 2, msecs: 100)

      user.user_stat.update!(first_unread_at: Time.now + 1.week)

      topic_user = TopicUser.find_by(topic_id: topic.id, user_id: user.id)

      topic_user.update!(last_read_post_number: 2)

      # ensure we have 2 notifications
      # fake notification on topic but it is read
      first_notification =
        Notification.create!(
          user_id: user.id,
          topic_id: topic.id,
          data: "{}",
          read: true,
          notification_type: 1,
        )

      freeze_time 1.minute.from_now
      PostAlerter.post_created(post2)

      second_notification =
        user.notifications.where(topic_id: topic.id).order(created_at: :desc).first
      second_notification.update!(read: true)

      sign_in(user)

      delete "/t/#{topic.id}/timings.json?last=1"

      expect(PostTiming.where(topic: topic, user: user, post_number: 2).exists?).to eq(false)
      expect(PostTiming.where(topic: topic, user: user, post_number: 1).exists?).to eq(true)

      expect(TopicUser.where(topic: topic, user: user, last_read_post_number: 1).exists?).to eq(
        true,
      )

      user.user_stat.reload
      expect(user.user_stat.first_unread_at).to eq_time(topic.updated_at)

      first_notification.reload
      second_notification.reload
      expect(first_notification.read).to eq(true)
      expect(second_notification.read).to eq(false)

      PostDestroyer.new(admin, post2).destroy

      delete "/t/#{topic.id}/timings.json?last=1"

      expect(PostTiming.where(topic: topic, user: user, post_number: 1).exists?).to eq(false)
      expect(TopicUser.where(topic: topic, user: user, last_read_post_number: nil).exists?).to eq(
        true,
      )
    end

    context "when logged in" do
      fab!(:user_topic) { Fabricate(:topic, user: user) }
      fab!(:user_post) { Fabricate(:post, user: user, topic: user_topic, post_number: 2) }

      before do
        sign_in(user)
        TopicUser.create!(topic: user_topic, user: user)
        PostTiming.create!(topic: user_topic, user: user, post_number: 2, msecs: 1000)
      end

      it "deletes the forum topic user and post timings records" do
        expect do delete "/t/#{user_topic.id}/timings.json" end.to change {
          topic_user_post_timings_count(user, user_topic)
        }.from([1, 1]).to([0, 0])
      end
    end

    context "for private messages" do
      fab!(:pm_post, :private_message_post)
      fab!(:pm_topic) { pm_post.topic }
      fab!(:pm_user) { pm_topic.user }

      before do
        sign_in(pm_user)
        TopicUser.create!(
          topic: pm_topic,
          user: pm_user,
          last_read_post_number: 1,
          notification_level: TopicUser.notification_levels[:watching],
        )
        PostTiming.create!(topic: pm_topic, user: pm_user, post_number: 1, msecs: 1000)
      end

      it "publishes a message to update the client-side tracking state" do
        messages =
          MessageBus.track_publish(PrivateMessageTopicTrackingState.user_channel(pm_user.id)) do
            delete "/t/#{pm_topic.id}/timings.json"
          end

        expect(messages.size).to eq(1)
        expect(messages.first.data["message_type"]).to eq("read")
        expect(messages.first.data["topic_id"]).to eq(pm_topic.id)
      end
    end
  end

  describe "#mute/unmute" do
    it "needs you to be logged in" do
      put "/t/99/mute.json"
      expect(response.status).to eq(403)
    end
  end

  describe "#recover" do
    it "does not recover a topic for an anonymous user" do
      put "/t/1/recover.json"
      expect(response.status).to eq(403)
    end

    describe "when logged in" do
      fab!(:topic) { Fabricate(:topic, user: user, deleted_at: Time.now, deleted_by: moderator) }
      fab!(:post) do
        Fabricate(
          :post,
          user: user,
          topic: topic,
          post_number: 1,
          deleted_at: Time.now,
          deleted_by: moderator,
        )
      end

      describe "without access" do
        it "raises an exception when the user doesn't have permission to delete the topic" do
          sign_in(user)
          put "/t/#{topic.id}/recover.json"
          expect(response).to be_forbidden
        end

        it "raises an exception when only the user's own deleted reply survives" do
          Fabricate(:post, topic: topic, user: user, post_number: 2, user_deleted: true)
          sign_in(user)

          put "/t/#{topic.id}/recover.json"

          expect(response).to be_forbidden
          expect(topic.reload).to be_trashed
        end
      end

      context "with permission" do
        before { sign_in(moderator) }

        it "recovers the topic" do
          put "/t/#{topic.id}/recover.json"
          topic.reload
          post.reload
          expect(response.status).to eq(200)
          expect(topic.trashed?).to be_falsey
          expect(post.trashed?).to be_falsey
        end
      end
    end

    context "when logged in as a category group moderator" do
      fab!(:private_category) do
        Fabricate(:private_category, group: Fabricate(:group), user: post_author1)
      end
      fab!(:category_moderation_group) do
        Fabricate(:category_moderation_group, category: private_category, group: group_user.group)
      end
      fab!(:private_topic) do
        Fabricate(
          :topic,
          user: post_author1,
          category: private_category,
          deleted_at: Time.now,
          deleted_by: moderator,
        )
      end
      fab!(:private_post) do
        Fabricate(
          :post,
          topic: private_topic,
          user: post_author1,
          post_number: 1,
          deleted_at: Time.now,
          deleted_by: moderator,
        )
      end

      before do
        SiteSetting.enable_category_group_moderation = true
        sign_in(user)
      end

      it "requires category group moderators to see a topic before recovering it" do
        put "/t/#{private_topic.id}/recover.json"

        expect(response).to be_forbidden
        expect(private_topic.reload.trashed?).to be_truthy

        private_category.set_permissions(group_user.group => :full)
        private_category.save!

        put "/t/#{private_topic.id}/recover.json"

        expect(response.status).to eq(200)
        expect(private_topic.reload.trashed?).to be_falsey
      end
    end
  end

  describe "#delete" do
    it "does not delete a topic for an anonymous user" do
      delete "/t/1.json"
      expect(response.status).to eq(403)
    end

    describe "when logged in" do
      fab!(:topic) { Fabricate(:topic, user: user, created_at: 48.hours.ago) }
      fab!(:post) { Fabricate(:post, topic: topic, user: user, post_number: 1) }

      describe "without access" do
        it "raises an exception when the user doesn't have permission to delete the topic" do
          sign_in(user)
          delete "/t/#{topic.id}.json"
          expect(response.status).to eq(422)
        end
      end

      describe "with permission" do
        before { sign_in(moderator) }

        it "deletes the topic" do
          delete "/t/#{topic.id}.json"
          expect(response.status).to eq(200)
          topic.reload
          expect(topic.trashed?).to be_truthy
        end
      end

      describe "with a member of delete_all_posts_and_topics_allowed_groups" do
        fab!(:group)
        fab!(:group_member, :user)

        before do
          group.add(group_member)
          SiteSetting.delete_all_posts_and_topics_allowed_groups = "1|2|#{group.id}"
          sign_in(group_member)
        end

        it "deletes the topic" do
          delete "/t/#{topic.id}.json"

          expect(response.status).to eq(200)
          expect(topic.reload.trashed?).to eq(true)
        end
      end
    end

    describe "force destroy" do
      let!(:post) { Fabricate(:post, topic: topic, user: user, post_number: 1) }

      before do
        SiteSetting.can_permanently_delete = true

        sign_in(admin)
      end

      it "permanently deletes the topic and deleted small actions, and sanitizes the audit log" do
        small_action_post = Fabricate(:small_action, topic: topic, user: user)
        PostDestroyer.new(Discourse.system_user, post, context: "Automated testing").destroy
        PostDestroyer.new(
          Discourse.system_user,
          small_action_post,
          context: "Automated testing",
        ).destroy

        delete "/t/#{topic.id}.json", params: { force_destroy: true }

        expect(response.status).to eq(200)

        expect(Topic.find_by(id: topic.id)).to eq(nil)
        expect(Post.find_by(id: post.id)).to eq(nil)
        expect(Post.find_by(id: small_action_post.id)).to eq(nil)

        expect(UserHistory.last).to have_attributes(
          action: UserHistory.actions[:delete_topic_permanently],
          acting_user_id: admin.id,
        )

        expect(UserHistory.where(topic_id: topic.id, details: "(permanently deleted)").count).to eq(
          2,
        )
      end

      it "rejects permanent deletion with a live first post or a remaining reply" do
        small_action_post = Fabricate(:small_action, topic: topic, user: user)
        PostDestroyer.new(
          Discourse.system_user,
          small_action_post,
          context: "Automated testing",
        ).destroy

        delete "/t/#{topic.id}.json", params: { force_destroy: true }

        expect(response.status).to eq(403)

        other_post = Fabricate(:post, topic: topic, user: user, post_number: 3)
        PostDestroyer.new(Discourse.system_user, post, context: "Automated testing").destroy

        delete "/t/#{topic.id}.json", params: { force_destroy: true }

        expect(response.status).to eq(403)
        expect(Post.with_deleted.find(other_post.id).deleted_at).to be_nil
      end
    end

    context "when logged in as the author of a recent topic without replies" do
      fab!(:author) { Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true) }
      fab!(:restricted_category) { Fabricate(:private_category, group: Fabricate(:group)) }
      fab!(:author_topic) do
        Fabricate(:topic, user: author, category: category, created_at: 1.hour.ago)
      end
      fab!(:author_post) { Fabricate(:post, topic: author_topic, user: author, post_number: 1) }

      before do
        author_topic.update!(posts_count: 1)
        sign_in(author)
      end

      it "deletes the topic while the author can see it" do
        delete "/t/#{author_topic.id}.json"

        expect(response.status).to eq(200)
        expect(author_post.reload.user_deleted).to eq(true)
      end

      it "refuses to delete the topic after staff move it to a category the author cannot see" do
        sign_in(admin)
        put "/t/#{author_topic.id}.json", params: { category_id: restricted_category.id }

        expect(response.status).to eq(200)
        expect(author_topic.reload.posts_count).to eq(1)

        sign_in(author)
        get "/t/#{author_topic.id}.json"
        expect(response.status).to eq(404)

        original_raw = author_post.reload.raw

        delete "/t/#{author_topic.id}.json"

        expect(response.status).to eq(422)
        expect(author_post.reload.user_deleted).to eq(false)
        expect(author_post.raw).to eq(original_raw)
        expect(author_topic.reload.closed?).to eq(false)
      end
    end

    context "when logged in as a category group moderator" do
      fab!(:private_category) do
        Fabricate(:private_category, group: Fabricate(:group), user: post_author1)
      end
      fab!(:category_moderation_group) do
        Fabricate(:category_moderation_group, category: private_category, group: group_user.group)
      end
      fab!(:private_topic) { Fabricate(:topic, category: private_category, user: post_author1) }
      fab!(:private_post) { Fabricate(:post, topic: private_topic, user: user, post_number: 1) }

      before do
        SiteSetting.enable_category_group_moderation = true
        sign_in(user)
      end

      it "requires category group moderators to see a topic before deleting it" do
        delete "/t/#{private_topic.id}.json"

        expect(response.status).to eq(422)
        expect(private_topic.reload.trashed?).to be_falsey

        private_category.set_permissions(group_user.group => :full)
        private_category.save!

        delete "/t/#{private_topic.id}.json"

        expect(response.status).to eq(200)
        expect(private_topic.reload.trashed?).to be_truthy
      end
    end
  end

  describe "#id_for_slug" do
    fab!(:topic) { Fabricate(:post, user: post_author1).topic }

    it "resolves visible slugs and rejects private or missing topics" do
      get "/t/id_for/#{topic.slug}.json"
      expect(response.status).to eq(200)
      json = response.parsed_body
      expect(json["topic_id"]).to eq(topic.id)
      expect(json["url"]).to eq(topic.url)
      expect(json["slug"]).to eq(topic.slug)

      get "/t/id_for/#{pm.slug}.json"
      expect(response).to be_forbidden

      get "/t/id_for/a-slug-that-does-not-exist.json"
      expect(response).to be_not_found
    end

    context "with a deleted topic" do
      it "hides deleted topics from anonymous users but resolves them for staff" do
        deleted_topic = Fabricate(:deleted_topic, user: post_author1)
        get "/t/id_for/#{deleted_topic.slug}.json"
        expect(response).to be_not_found

        sign_in(admin)

        get "/t/id_for/#{deleted_topic.slug}.json"
        expect(response).to be_successful
      end

      it "returns 403 for a deleted topic in a category the user cannot see" do
        group = Fabricate(:group)
        category = Fabricate(:category, user: post_author1)
        category.set_permissions(group => :full)
        category.save!
        deleted_topic =
          Fabricate(:topic, category: category, deleted_at: 1.day.ago, user: post_author1)

        get "/t/id_for/#{deleted_topic.slug}.json"
        expect(response).to be_forbidden
      end
    end

    it "returns the live topic when a deleted topic shares its slug" do
      deleted_topic = Fabricate(:deleted_topic, title: "Shadowed Topic A", user: post_author1)
      deleted_topic.update_column(:slug, "shadowed-slug")
      live_topic = Fabricate(:topic, title: "Shadowed Topic B", user: post_author1)
      live_topic.update_column(:slug, "shadowed-slug")

      get "/t/id_for/shadowed-slug.json"

      expect(response).to be_successful
      expect(response.parsed_body["topic_id"]).to eq(live_topic.id)
    end
  end
end
