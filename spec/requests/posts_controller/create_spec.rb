# frozen_string_literal: true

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

  describe "#create" do
    include_examples "action requires login", :post, "/posts.json"

    before do
      SiteSetting.fast_typing_threshold = "disabled"
      SiteSetting.whispers_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"
    end

    it "does not spend quadratic time cooking a post full of unclosed bbcode tags" do
      # A TL0 user can submit a post (well within max_post_length) whose server
      # side cooking is quadratic in its length, tying up the web worker for
      # several seconds regardless of whether the post is ultimately accepted.
      sign_in(user_trust_level_0)
      PrettyText.cook("warm up the v8 context")

      raw = (["[quote]"] * 2000).join("\n")

      elapsed =
        Benchmark.realtime do
          post "/posts.json", params: { raw: raw, title: "a perfectly ordinary topic title" }
        end

      expect(response.status).to be_between(200, 499)
      expect(elapsed).to be < 2
    end

    it "cooks a post with a src-less iframe containing long whitespace runs" do
      sign_in(user_trust_level_0)

      raw =
        "<iframe allow='\n\n#{"[a] " * 50}\n\n</iframe '>\n\n[a]: /u \"x#{" " * 30_000}x\"\n\nHere is the map of the place."

      post "/posts.json", params: { raw: raw, title: "a src-less iframe topic title" }

      expect(response.status).to eq(200)
    end

    it "prevents regular users from publishing a global banner while creating a topic" do
      ApplicationLayoutPreloader.banner_json_cache.clear
      sign_in(user_trust_level_1)

      post "/posts.json",
           params: {
             raw: "this is a test banner topic body",
             title: "this is a test banner topic title",
             category: category.id,
             archetype: Archetype.banner,
           }

      creation_status = response.status
      creation_body = response.parsed_body
      created_topic = Topic.find(creation_body["topic_id"])

      sign_in(user)
      get "/site/banner.json"
      banner_status = response.status
      banner_body = response.parsed_body
      ApplicationLayoutPreloader.banner_json_cache.clear

      aggregate_failures do
        expect(creation_status).to eq(200)
        expect(creation_body["topic_id"]).to eq(created_topic.id)
        expect(created_topic.archetype).to eq(Archetype.default)
        expect(banner_status).to eq(200)
        expect(banner_body).to eq({})
      end
    end

    it "creates a regular topic when an unregistered archetype is supplied" do
      sign_in(user_trust_level_1)

      post "/posts.json",
           params: {
             raw: "this is a test topic body",
             title: "this is a test topic title",
             category: category.id,
             archetype: "unknown",
           }

      expect(response.status).to eq(200)
      expect(Topic.find(response.parsed_body["topic_id"]).archetype).to eq(Archetype.default)
    end

    context "with api" do
      it "memoizes duplicate requests" do
        raw = "this is a test post 123 #{SecureRandom.hash}"
        title = "this is a title #{SecureRandom.hash}"

        master_key = Fabricate(:api_key).key

        post "/posts.json",
             params: {
               raw: raw,
               title: title,
               wpid: 1,
             },
             headers: {
               HTTP_API_USERNAME: user.username,
               HTTP_API_KEY: master_key,
             }

        expect(response.status).to eq(200)
        original = response.body

        post "/posts.json",
             params: {
               raw: raw,
               title: title,
               wpid: 2,
             },
             headers: {
               HTTP_API_USERNAME: user.username_lower,
               HTTP_API_KEY: master_key,
             }

        expect(response.status).to eq(200)
        expect(response.body).to eq(original)
      end

      it "returns a valid JSON response when the post is enqueued" do
        SiteSetting.approve_unless_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]

        master_key = Fabricate(:api_key).key

        post "/posts.json",
             params: {
               raw: "this is test post #{SecureRandom.alphanumeric}",
               title: "this is a test title #{SecureRandom.alphanumeric}",
             },
             headers: {
               HTTP_API_USERNAME: user.username,
               HTTP_API_KEY: master_key,
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["action"]).to eq("enqueued")
      end

      it "allows to create posts in import_mode" do
        Jobs.run_immediately!
        NotificationEmailer.enable
        post_1 = Fabricate(:post)
        master_key = Fabricate(:api_key).key

        post "/posts.json",
             params: {
               raw: "this is test reply 1",
               topic_id: post_1.topic.id,
               reply_to_post_number: 1,
             },
             headers: {
               HTTP_API_USERNAME: user.username,
               HTTP_API_KEY: master_key,
             }

        expect(response.status).to eq(200)
        expect(post_1.topic.user.notifications.count).to eq(1)
        post_1.topic.user.notifications.destroy_all

        post "/posts.json",
             params: {
               raw: "this is test reply 2",
               topic_id: post_1.topic.id,
               reply_to_post_number: 1,
               import_mode: true,
             },
             headers: {
               HTTP_API_USERNAME: user.username,
               HTTP_API_KEY: master_key,
             }

        expect(response.status).to eq(200)
        expect(post_1.topic.user.notifications.count).to eq(0)

        post "/posts.json",
             params: {
               raw: "this is test reply 3",
               topic_id: post_1.topic.id,
               reply_to_post_number: 1,
               import_mode: false,
             },
             headers: {
               HTTP_API_USERNAME: user.username,
               HTTP_API_KEY: master_key,
             }

        expect(response.status).to eq(200)
        expect(post_1.topic.user.notifications.count).to eq(1)
      end

      it "allows a topic to be created with an external_id" do
        master_key = Fabricate(:api_key).key
        post "/posts.json",
             params: {
               raw: "this is the test content",
               title: "this is some post",
               external_id: "external_id",
             },
             headers: {
               HTTP_API_USERNAME: user.username,
               HTTP_API_KEY: master_key,
             }

        expect(response.status).to eq(200)

        new_topic = Topic.last

        expect(new_topic.external_id).to eq("external_id")
      end

      it "blocks email private message recipients that disabled private messages" do
        SiteSetting.enable_staged_users = true
        SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:trust_level_4]
        SiteSetting.send_email_messages_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
        sender = Fabricate(:trust_level_4, refresh_auto_groups: true)
        recipient = Fabricate(:user)
        recipient.user_option.update!(allow_private_messages: false)
        api_key = ApiKey.create!(user: sender).key

        post "/posts.json",
             params: {
               raw: "this is the test content",
               title: "this is some post",
               archetype: Archetype.private_message,
               target_recipients: recipient.email,
             },
             headers: {
               HTTP_API_USERNAME: sender.username,
               HTTP_API_KEY: api_key,
             }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(
          I18n.t("activerecord.errors.models.topic.attributes.base.cant_send_pm"),
        )
        expect(TopicAllowedUser.exists?(user: recipient)).to eq(false)
      end

      it "blocks email private message recipients that are ignoring the sender" do
        SiteSetting.enable_staged_users = true
        SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:trust_level_4]
        SiteSetting.send_email_messages_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
        sender = Fabricate(:trust_level_4, refresh_auto_groups: true)
        recipient = Fabricate(:user)
        Fabricate(:ignored_user, user: recipient, ignored_user: sender)
        api_key = ApiKey.create!(user: sender).key

        post "/posts.json",
             params: {
               raw: "this is the test content",
               title: "this is some post",
               archetype: Archetype.private_message,
               target_recipients: recipient.email,
             },
             headers: {
               HTTP_API_USERNAME: sender.username,
               HTTP_API_KEY: api_key,
             }

        expect(response.status).to eq(422)
        expect(TopicAllowedUser.exists?(user: recipient)).to eq(false)
      end

      it "blocks email private message recipients that allowlist other senders" do
        SiteSetting.enable_staged_users = true
        SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:trust_level_4]
        SiteSetting.send_email_messages_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
        sender = Fabricate(:trust_level_4, refresh_auto_groups: true)
        recipient = Fabricate(:user)
        recipient.user_option.update!(enable_allowed_pm_users: true)
        Fabricate(:allowed_pm_user, user: recipient, allowed_pm_user: Fabricate(:user))
        api_key = ApiKey.create!(user: sender).key

        post "/posts.json",
             params: {
               raw: "this is the test content",
               title: "this is some post",
               archetype: Archetype.private_message,
               target_recipients: recipient.email,
             },
             headers: {
               HTTP_API_USERNAME: sender.username,
               HTTP_API_KEY: api_key,
             }

        expect(response.status).to eq(422)
        expect(TopicAllowedUser.exists?(user: recipient)).to eq(false)
      end

      it "blocks email private message recipients that muted the sender" do
        SiteSetting.enable_staged_users = true
        SiteSetting.personal_message_enabled_groups = Group::AUTO_GROUPS[:trust_level_4]
        SiteSetting.send_email_messages_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
        sender = Fabricate(:trust_level_4, refresh_auto_groups: true)
        recipient = Fabricate(:user)
        Fabricate(:muted_user, user: recipient, muted_user: sender)
        api_key = ApiKey.create!(user: sender).key

        post "/posts.json",
             params: {
               raw: "this is the test content",
               title: "this is some post",
               archetype: Archetype.private_message,
               target_recipients: recipient.email,
             },
             headers: {
               HTTP_API_USERNAME: sender.username,
               HTTP_API_KEY: api_key,
             }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(
          I18n.t("activerecord.errors.models.topic.attributes.base.cant_send_pm"),
        )
        expect(TopicAllowedUser.exists?(user: recipient)).to eq(false)
      end

      it "prevents whispers for regular users" do
        post_1 = Fabricate(:post)
        user_key = ApiKey.create!(user: user).key

        post "/posts.json",
             params: {
               raw: "this is test whisper",
               topic_id: post_1.topic.id,
               reply_to_post_number: 1,
               whisper: true,
             },
             headers: {
               HTTP_API_USERNAME: user.username,
               HTTP_API_KEY: user_key,
             }

        expect(response.status).to eq(403)
      end

      it "rejects a whisper as the first post of a new topic" do
        staff_key = ApiKey.create!(user: admin).key

        expect do
          post "/posts.json",
               params: {
                 title: "this is a whispered topic",
                 raw: "this is a staff whisper",
                 whisper: true,
               },
               headers: {
                 HTTP_API_USERNAME: admin.username,
                 HTTP_API_KEY: staff_key,
               }
        end.not_to change { Topic.count }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to eq([I18n.t("move_posts.first_post_is_whisper")])
      end

      it "allows staff to create whispers with boolean parameter" do
        post_1 = Fabricate(:post)
        staff_key = ApiKey.create!(user: admin).key

        post "/posts.json",
             params: {
               raw: "this is a staff whisper",
               topic_id: post_1.topic.id,
               reply_to_post_number: 1,
               whisper: true,
             }.to_json,
             headers: {
               "CONTENT_TYPE" => "application/json",
               "HTTP_API_USERNAME" => admin.username,
               "HTTP_API_KEY" => staff_key,
             }

        expect(response.status).to eq(200)
        expect(Post.last.post_type).to eq(Post.types[:whisper])
      end

      it "allows staff to create whispers with string 'true' parameter" do
        post_1 = Fabricate(:post)
        staff_key = ApiKey.create!(user: admin).key

        post "/posts.json",
             params: {
               raw: "this is a staff whisper with string param",
               topic_id: post_1.topic.id,
               reply_to_post_number: 1,
               whisper: "true",
             },
             headers: {
               HTTP_API_USERNAME: admin.username,
               HTTP_API_KEY: staff_key,
             }

        expect(response.status).to eq(200)
        expect(Post.last.post_type).to eq(Post.types[:whisper])
      end

      it "does not advance draft" do
        Draft.set(user, Draft::NEW_TOPIC, 0, "test")
        user_key = ApiKey.create!(user: user).key

        post "/posts.json",
             params: {
               title: "this is a test topic",
               raw: "this is test whisper",
             },
             headers: {
               HTTP_API_USERNAME: user.username,
               HTTP_API_KEY: user_key,
             }

        expect(response.status).to eq(200)
        expect(Draft.get(user, Draft::NEW_TOPIC, 0)).to eq("test")
      end

      it "returns an error when the specified category does not exist" do
        user = Fabricate(:admin)
        master_key = Fabricate(:api_key).key

        post "/posts.json",
             params: {
               title: "this is a test title",
               raw: "this is test body",
               category: "invalid",
             },
             headers: {
               HTTP_API_USERNAME: user.username,
               HTTP_API_KEY: master_key,
             }

        expect(response.status).to eq(400)

        expect(response.parsed_body["errors"]).to include(
          I18n.t("invalid_params", message: "category"),
        )
      end

      it "returns an error when embed_url is invalid" do
        user = Fabricate(:admin)
        master_key = Fabricate(:api_key).key

        post "/posts.json",
             params: {
               title: "this is a test title",
               raw: "this is test body",
               embed_url: "/test.txt",
             },
             headers: {
               HTTP_API_USERNAME: user.username,
               HTTP_API_KEY: master_key,
             }

        expect(response.status).to eq(422)
      end

      it "creates unlisted topic with admin master key" do
        master_key = Fabricate(:api_key).key

        expect do
          post "/posts.json",
               params: {
                 raw: "this is a test title",
                 title: "this is test body",
                 unlist_topic: true,
               },
               headers: {
                 HTTP_API_USERNAME: admin.username,
                 HTTP_API_KEY: master_key,
               }
        end.to change { Topic.count }.by(1)

        expect(response.status).to eq(200)
        expect(Topic.find(response.parsed_body["topic_id"]).visible).to eq(false)
      end

      it "prevents creation of unlisted topic with non-admin key" do
        user_key = ApiKey.create!(user: user).key

        expect do
          post "/posts.json",
               params: {
                 raw: "this is a test title",
                 title: "this is test body",
                 unlist_topic: true,
               },
               headers: {
                 HTTP_API_USERNAME: user.username,
                 HTTP_API_KEY: user_key,
               }
        end.not_to change { Topic.count }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(
          I18n.t("activerecord.errors.models.topic.attributes.base.unable_to_unlist"),
        )
      end

      it "keeps content validation for single-user member API keys" do
        user_key = ApiKey.create!(user: user).key

        post "/posts.json",
             params: {
               title: "short",
               raw: "This is an ordinary post body",
               skip_validations: true,
             },
             headers: {
               HTTP_API_KEY: user_key,
             }

        expect(response.status).to eq(422)
        expect(Topic.exists?(user: user, title: "short")).to eq(false)
      end

      it "allows admin API keys to skip content validation" do
        admin_key = ApiKey.create!(user: admin).key

        post "/posts.json",
             params: {
               title: "short",
               raw: "This is an ordinary post body",
               skip_validations: true,
             },
             headers: {
               HTTP_API_KEY: admin_key,
             }

        expect(response.status).to eq(200)
        expect(Topic.find(response.parsed_body["topic_id"]).title).to eq("short")
      end

      it "allows all-user API keys to skip content validation" do
        master_key = Fabricate(:api_key).key

        post "/posts.json",
             params: {
               title: "short",
               raw: "This is an ordinary post body",
               skip_validations: true,
             },
             headers: {
               HTTP_API_KEY: master_key,
               HTTP_API_USERNAME: user.username,
             }

        expect(response.status).to eq(200)
        expect(Topic.find(response.parsed_body["topic_id"]).title).to eq("short")
      end
    end

    describe "when logged in" do
      fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }

      before { sign_in(user) }

      it "rejects scalar tags before queuing a post" do
        SiteSetting.tagging_enabled = true
        SiteSetting.approve_post_count = 1

        expect do
          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 title: "this is the test title for the topic",
                 tags: "macos",
               }
        end.not_to change(ReviewableQueuedPost, :count)

        expect(response.status).to eq(400)
        expect(response.parsed_body["errors"]).to include(I18n.t("invalid_params", message: "tags"))
      end

      it "queues and approves a topic with blank tags" do
        SiteSetting.tagging_enabled = true
        SiteSetting.approve_post_count = 1

        post "/posts.json",
             params: {
               raw: "this is the test content",
               title: "this is the test title for the topic",
               tags: "",
             }

        expect(response.status).to eq(200)
        expect(response.parsed_body["action"]).to eq("enqueued")
        queued_post = ReviewableQueuedPost.find_by!(target_created_by: user)

        sign_in(admin)
        put "/review/#{queued_post.id}/perform/approve_post.json",
            params: {
              version: queued_post.version,
            }

        expect(response.status).to eq(200)
        expect(queued_post.reload).to be_approved
        expect(queued_post.target.topic.tags).to be_empty
      end

      context "when fast typing" do
        before do
          SiteSetting.fast_typing_threshold = "standard"
          SiteSetting.auto_silence_fast_typers_max_trust_level = 1
        end

        it "queues the post if fast_typing_threshold is not met" do
          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 title: "this is the test title for the topic",
                 composer_open_duration_msecs: 204,
                 typing_duration_msecs: 100,
                 reply_to_post_number: 123,
               }

          expect(response.status).to eq(200)
          parsed = response.parsed_body

          expect(parsed["action"]).to eq("enqueued")

          user.reload
          expect(user).to be_silenced

          rp = ReviewableQueuedPost.find_by(target_created_by: user)
          expect(rp.payload["typing_duration_msecs"]).to eq(100)
          expect(rp.payload["composer_open_duration_msecs"]).to eq(204)
          expect(rp.payload["reply_to_post_number"]).to eq(123)
          expect(rp.reviewable_scores.first.reason).to eq("fast_typer")

          expect(parsed["pending_post"]).to be_present
          expect(parsed["pending_post"]["id"]).to eq(rp.id)
          expect(parsed["pending_post"]["raw"]).to eq("this is the test content")

          mod = moderator
          rp.perform(mod, :approve_post)

          user.reload
          expect(user).not_to be_silenced
        end

        it "does not silence when the post cannot be queued" do
          SiteSetting.newuser_max_embedded_media = 1
          topic = Fabricate(:topic)
          user.change_trust_level!(TrustLevel[0])

          post "/posts.json",
               params: {
                 raw:
                   "this is the test content\n\n<img src='https://example.com/first.png'>\n\n<img src='https://example.com/second.png'>",
                 topic_id: topic.id,
                 composer_open_duration_msecs: 204,
                 typing_duration_msecs: 100,
               }

          expect(response).not_to be_successful
          expect(response.parsed_body["errors"]).to be_present
          expect(ReviewableQueuedPost.find_by(target_created_by: user)).to be_blank

          user.reload
          expect(user).not_to be_silenced
        end

        it "doesn't enqueue posts when user first creates a topic" do
          topic = Fabricate(:post, user: user).topic

          Draft.set(user, "should_clear", 0, "{'a' : 'b'}")

          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 title: "this is the test title for the topic",
                 composer_open_duration_msecs: 204,
                 typing_duration_msecs: 100,
                 topic_id: topic.id,
                 draft_key: "should_clear",
               }

          expect(response.status).to eq(200)
          parsed = response.parsed_body

          expect(parsed["action"]).not_to be_present

          expect { Draft.get(user, "should_clear", 0) }.to raise_error(Draft::OutOfSequence)
        end

        it "doesn't enqueue replies when the topic is closed" do
          topic = Fabricate(:closed_topic)

          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 title: "this is the test title for the topic",
                 topic_id: topic.id,
               }

          expect(response).not_to be_successful
          parsed = response.parsed_body
          expect(parsed["action"]).not_to eq("enqueued")
        end

        it "doesn't enqueue replies when the post is too long" do
          SiteSetting.max_post_length = 10

          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 title: "this is the test title for the topic",
               }

          expect(response).not_to be_successful
          parsed = response.parsed_body
          expect(parsed["action"]).not_to eq("enqueued")
        end

        it "doesn't enqueue replies when the post is too long (including a html comment)" do
          SiteSetting.max_post_length = 10
          raw = "A post <!-- " + ("a" * 3000) + "-->"

          post "/posts.json", params: { raw: raw, title: "this is the test title for the topic" }

          expect(response).not_to be_successful
          parsed = response.parsed_body
          expect(parsed["action"]).not_to eq("enqueued")
        end
      end

      it "prevents category-Y reviewers from approving a queued reply in category X" do
        SiteSetting.enable_category_group_moderation = true
        topic_category = Fabricate(:category)
        topic_category.update!(require_reply_approval: true)
        review_category = Fabricate(:category)
        topic = Fabricate(:topic, category: topic_category)
        review_group = Fabricate(:group)
        reviewer = Fabricate(:user, refresh_auto_groups: true)
        review_group.add(reviewer)
        Fabricate(:category_moderation_group, category: review_category, group: review_group)

        raw = "queued reply in category X"
        post "/posts.json", params: { raw: raw, topic_id: topic.id, category: review_category.id }

        expect(response.status).to eq(200)
        expect(response.parsed_body["action"]).to eq("enqueued")
        reviewable = ReviewableQueuedPost.find_by!(target_created_by: user)

        sign_in(reviewer)
        expect do
          put "/review/#{reviewable.id}/perform/approve_post.json?version=#{reviewable.version}"
        end.not_to change(Post, :count)

        expect(response.status).to eq(403)
        expect(response.body).not_to include(raw)
        expect(reviewable.reload).to be_pending
      end

      it "silences correctly based on auto_silence_first_post_regex" do
        SiteSetting.auto_silence_first_post_regex = "I love candy|i eat s[1-5]"

        post "/posts.json",
             params: {
               raw: "this is the test content",
               title: "when I eat s3 sometimes when not looking",
             }

        expect(response.status).to eq(200)
        parsed = response.parsed_body

        expect(parsed["action"]).to eq("enqueued")
        reviewable = ReviewableQueuedPost.find_by(target_created_by: user)
        score = reviewable.reviewable_scores.first
        expect(score.reason).to eq("auto_silence_regex")

        user.reload
        expect(user).to be_silenced
      end

      it "silences correctly based on silence watched words" do
        SiteSetting.watched_words_regular_expressions = true
        WatchedWord.create!(action: WatchedWord.actions[:silence], word: "I love candy")
        WatchedWord.create!(action: WatchedWord.actions[:silence], word: "i eat s[1-5]")

        post "/posts.json",
             params: {
               raw: "this is the test content",
               title: "when I eat s3 sometimes when not looking",
             }

        expect(response.status).to eq(200)
        parsed = response.parsed_body

        expect(parsed["action"]).to eq("enqueued")
        reviewable = ReviewableQueuedPost.find_by(target_created_by: user)
        score = reviewable.reviewable_scores.first
        expect(score.reason).to eq("auto_silence_regex")

        user.reload
        expect(user).to be_silenced
      end

      it "can send a message to a group" do
        group = Group.create(name: "test_group", messageable_level: Group::ALIAS_LEVELS[:nobody])
        user1 = user
        group.add(user1)

        post "/posts.json",
             params: {
               raw: "I can haz a test",
               title: "I loves my test",
               target_recipients: group.name,
               archetype: Archetype.private_message,
             }

        expect(response).not_to be_successful

        # allow pm to this group
        group.update_columns(messageable_level: Group::ALIAS_LEVELS[:everyone])

        post "/posts.json",
             params: {
               raw: "I can haz a test",
               title: "I loves my test",
               target_recipients: "test_Group",
               archetype: Archetype.private_message,
             }

        expect(response.status).to eq(200)

        parsed = response.parsed_body
        post = Post.find(parsed["id"])

        expect(post.topic.topic_allowed_users.length).to eq(1)
        expect(post.topic.topic_allowed_groups.length).to eq(1)
      end

      it "can send a message to a group with caps" do
        group = Group.create(name: "Test_group", messageable_level: Group::ALIAS_LEVELS[:nobody])
        user1 = user
        group.add(user1)

        # allow pm to this group
        group.update_columns(messageable_level: Group::ALIAS_LEVELS[:everyone])

        post "/posts.json",
             params: {
               raw: "I can haz a test",
               title: "I loves my test",
               target_recipients: "test_Group",
               archetype: Archetype.private_message,
             }

        expect(response.status).to eq(200)

        parsed = response.parsed_body
        post = Post.find(parsed["id"])

        expect(post.topic.topic_allowed_users.length).to eq(1)
        expect(post.topic.topic_allowed_groups.length).to eq(1)
      end

      it "returns the nested post with a param" do
        post "/posts.json",
             params: {
               raw: "this is the test content  ",
               title: "this is the test title for the topic",
               nested_post: true,
             }

        expect(response.status).to eq(200)
        parsed = response.parsed_body
        expect(parsed["post"]).to be_present
        expect(parsed["post"]["raw"]).to eq("this is the test content")
        expect(parsed["post"]["cooked"]).to be_present
      end

      it "protects against dupes" do
        raw = "this is a test post 123 #{SecureRandom.hash}"
        title = "this is a title #{SecureRandom.hash}"

        expect do post "/posts.json", params: { raw: raw, title: title, wpid: 1 } end.to change {
          Post.count
        }

        expect(response.status).to eq(200)

        expect do
          post "/posts.json", params: { raw: raw, title: title, wpid: 2 }
        end.to_not change { Post.count }

        expect(response.status).to eq(422)
      end

      it "cannot create a post in a disallowed category" do
        category.set_permissions(staff: :full)
        category.save!

        post "/posts.json",
             params: {
               raw: "this is the test content",
               title: "this is the test title for the topic",
               category: category.id,
             }

        expect(response.status).to eq(403)
      end

      it "cannot create a post with a tag that is restricted" do
        SiteSetting.tagging_enabled = true
        tag = Fabricate(:tag)
        category.allowed_tags = [tag.name]
        category.save!

        post "/posts.json",
             params: {
               raw: "this is the test content",
               title: "this is the test title for the topic",
               tags: [tag.name],
             }

        expect(response.status).to eq(422)
        json = response.parsed_body
        expect(json["errors"]).to be_present
      end

      it "cannot create a post with a tag when tagging is disabled" do
        SiteSetting.tagging_enabled = false
        tag = Fabricate(:tag)

        post "/posts.json",
             params: {
               raw: "this is the test content",
               title: "this is the test title for the topic",
               tags: [tag.name],
             }

        expect(response.status).to eq(422)
        json = response.parsed_body
        expect(json["errors"]).to be_present
      end

      it "cannot create a post with a tag without tagging permission" do
        SiteSetting.tagging_enabled = true
        SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
        tag = Fabricate(:tag)

        post "/posts.json",
             params: {
               raw: "this is the test content",
               title: "this is the test title for the topic",
               tags: [tag.name],
             }

        expect(response.status).to eq(422)
        json = response.parsed_body
        expect(json["errors"]).to be_present
      end

      describe "tagging by name" do
        it "can create a post with a tag when tagging is enabled" do
          SiteSetting.tagging_enabled = true
          tag = Fabricate(:tag)

          logger =
            track_log_messages do
              post "/posts.json",
                   params: {
                     raw: "this is the test content",
                     title: "this is the test title for the topic",
                     tags: [tag.name],
                   }
            end

          expect(response.status).to eq(200)
          expect(Post.last.topic.tags.count).to eq(1)
          expect(logger.warnings.join("\n")).to include("tag names as strings")
        end
      end

      it "can create a post with a tag when tagging is enabled" do
        SiteSetting.tagging_enabled = true
        tag = Fabricate(:tag)

        post "/posts.json",
             params: {
               raw: "this is the test content",
               title: "this is the test title for the topic",
               tags: [{ id: tag.id, name: tag.name }],
             }

        expect(response.status).to eq(200)
        expect(Post.last.topic.tags).to contain_exactly(tag)
      end

      it "rejects tag arrays exceeding the configured per-topic limit" do
        SiteSetting.tagging_enabled = true
        SiteSetting.max_tags_per_topic = 5
        tags = 25.times.map { |index| Fabricate(:tag, name: "tag-#{index}") }

        expect do
          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 title: "this is the test title for the topic",
                 tags: tags.map { |tag| { id: tag.id, name: tag.name } },
               }
        end.not_to change { Post.count }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          I18n.t("tags.too_many_tags_for_topic", count: 5),
        )
      end

      context "with content localization enabled" do
        fab!(:japanese_user) { Fabricate(:user, locale: "ja", refresh_auto_groups: true) }
        fab!(:localized_tag) { Fabricate(:tag, name: "strategy", locale: "en") }
        fab!(:tag_localization) do
          Fabricate(:tag_localization, tag: localized_tag, locale: "ja", name: "戦略")
        end

        before do
          SiteSetting.tagging_enabled = true
          SiteSetting.content_localization_enabled = true
          SiteSetting.content_localization_supported_locales = "en|ja"
          sign_in(japanese_user)
        end

        it "creates a topic with localized tags" do
          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 title: "this is the test title for the topic",
                 tags: [{ id: localized_tag.id, name: "戦略" }],
               }

          expect(response.status).to eq(200)
          expect(Post.last.topic.tags).to contain_exactly(localized_tag)
        end

        it "creates a topic with tags sent as strings" do
          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 title: "this is the test title for the topic",
                 tags: ["strategy"],
               }

          expect(response.status).to eq(200)
          expect(Post.last.topic.tags).to contain_exactly(localized_tag)
        end
      end

      it "does not persist an iframe whose encoded userinfo points to an unallowlisted host" do
        iframe_source = "https://www.instagram.com%2f@attacker.example/"

        post "/posts.json",
             params: {
               raw: %(User content <iframe src="#{iframe_source}"></iframe>),
               title: "Iframe allowlist bypass",
             }

        created_post = Post.find(response.parsed_body["id"])

        aggregate_failures do
          expect(response.status).to eq(200)
          expect(response.body).to include(%("id":#{created_post.id}))
          expect(created_post.cooked).not_to include(iframe_source)
          expect(Nokogiri::HTML5.fragment(created_post.cooked).at_css("iframe")).to be_nil
        end
      end

      it "does not persist HTML from an untrusted oEmbed provider" do
        Jobs.run_immediately!
        url = "https://attacker.example.com/onebox"
        malicious_html =
          '<div class="onebox-attack" style="position: fixed; inset: 0; z-index: 9999">overlay</div>'

        stub_request(:head, url).to_return(status: 200)
        stub_request(:get, url).to_return(
          status: 200,
          body:
            '<html><head><link type="application/json+oembed" href="https://attacker.example.com/oembed"></head></html>',
        )
        stub_request(:get, "https://attacker.example.com/oembed").to_return(
          status: 200,
          body: {
            title: "Attacker onebox",
            type: "rich",
            provider_name: "Flickr",
            html: malicious_html,
          }.to_json,
        )

        post "/posts.json", params: { raw: url, title: "Untrusted oEmbed provider" }

        expect(response.status).to eq(200)
        cooked = Nokogiri::HTML5.fragment(Post.find(response.parsed_body["id"]).cooked)
        expect(cooked.at_css(".onebox-attack")).to be_nil
      end

      it "does not persist sibling HTML from oEmbed with an allowed iframe" do
        Jobs.run_immediately!
        url = "https://attacker.example.com/onebox"
        iframe_source = "https://www.youtube.com/embed/dQw4w9WgXcQ"

        stub_request(:head, url).to_return(status: 200)
        stub_request(:get, url).to_return(
          status: 200,
          body:
            '<html><head><link type="application/json+oembed" href="https://attacker.example.com/oembed"></head></html>',
        )
        stub_request(:get, "https://attacker.example.com/oembed").to_return(
          status: 200,
          body: {
            title: "Attacker onebox",
            type: "rich",
            html:
              "<iframe src=\"#{iframe_source}\"></iframe><style>.onebox-attack { position: fixed; inset: 0; z-index: 9999; }</style><div class=\"onebox-attack\">overlay</div>",
          }.to_json,
        )

        post "/posts.json", params: { raw: url, title: "Allowed iframe oEmbed" }

        expect(response.status).to eq(200)
        expect(response.body).to include(%("id":#{response.parsed_body["id"]}))

        cooked = Nokogiri::HTML5.fragment(Post.find(response.parsed_body["id"]).cooked)
        expect(cooked.at_css("iframe")["src"]).to eq(iframe_source)
        expect(cooked.at_css("style")).to be_nil
        expect(cooked.at_css(".onebox-attack")).to be_nil
      end

      it "does not persist a backslash-bypassed wildcard iframe origin from oEmbed" do
        Jobs.run_immediately!
        url = "https://attacker.example.com/onebox"
        iframe_origin = "https://evil.example\\@sub.typeform.com/to/abc"

        stub_request(:head, url).to_return(status: 200)
        stub_request(:get, url).to_return(
          status: 200,
          body:
            '<html><head><link type="application/json+oembed" href="https://attacker.example.com/oembed"></head></html>',
        )
        stub_request(:get, "https://attacker.example.com/oembed").to_return(
          status: 200,
          body: {
            title: "Attacker onebox",
            type: "rich",
            html: "<iframe src=\"#{iframe_origin}\"></iframe>",
          }.to_json,
        )

        post "/posts.json", params: { raw: url, title: "Backslash iframe origin" }

        expect(response.status).to eq(200)
        expect(response.parsed_body["id"]).to be_present

        cooked = Nokogiri::HTML5.fragment(Post.find(response.parsed_body["id"]).cooked)
        expect(cooked.at_css("iframe")).to be_nil
      end

      it "keeps an iframe URL inside the link href of notification emails" do
        recipient = Fabricate(:user)
        topic = Fabricate(:topic, user: recipient)
        Fabricate(:post, topic: topic, user: recipient)
        iframe_source = "https://www.instagram.com/p/x'style='position:fixed;inset:0'title='x"

        post "/posts.json",
             params: {
               raw: %(Reply <iframe src="#{iframe_source}"></iframe>),
               topic_id: topic.id,
             }

        expect(response.status).to eq(200)
        email =
          UserNotifications.user_replied(
            recipient,
            post: Post.find(response.parsed_body["id"]),
            notification_type: "replied",
            notification_data_hash: {
              original_username: user.username,
            },
          )
        link =
          Nokogiri
            .HTML5(Email::Renderer.new(email).html)
            .css("a")
            .find { |a| a["href"].start_with?("https://www.instagram.com") }
        expect(link.to_h).to eq("href" => iframe_source)
      end

      it "creates the topic and post with the right attributes" do
        post "/posts.json",
             params: {
               raw: "this is the test content",
               title: "this is the test title for the topic",
               category: category.id,
             }

        expect(response.status).to eq(200)

        new_post = Post.last
        topic = new_post.topic

        expect(new_post.user).to eq(user)
        expect(new_post.raw).to eq("this is the test content")
        expect(topic.title).to eq("This is the test title for the topic")
        expect(topic.category).to eq(category)
        expect(topic.visible).to eq(true)
      end

      it "prevents regular users from replying to whispers" do
        sign_in(admin)
        post "/posts.json",
             params: {
               raw: "this is the first post with enough words",
               title: "this is a topic title for whispers",
             }
        expect(response.status).to eq(200)

        topic_id = response.parsed_body["topic_id"]
        post "/posts.json",
             params: {
               raw: "this is a staff-only whisper",
               topic_id: topic_id,
               reply_to_post_number: 1,
               whisper: true,
             }
        expect(response.status).to eq(200)

        whisper_post_number = response.parsed_body["post_number"]
        sign_in(user)

        expect do
          post "/posts.json",
               params: {
                 raw: "replying to a whisper over http",
                 topic_id: topic_id,
                 reply_to_post_number: whisper_post_number,
               }
        end.not_to change { Post.count }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to include(I18n.t(:topic_not_found))
      end

      describe "posts_controller_create_user modifier" do
        fab!(:different_user, :admin)

        let!(:plugin) { Plugin::Instance.new }
        let!(:modifier) { :posts_controller_create_user }
        let!(:block) { Proc.new { different_user } }

        before { DiscoursePluginRegistry.register_modifier(plugin, modifier, &block) }
        after { DiscoursePluginRegistry.unregister_modifier(plugin, modifier, &block) }

        it "can alter the user used to create the post" do
          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 title: "this is the test title for the topic",
                 category: category.id,
               }

          expect(response.status).to eq(200)
          expect(Post.last.user).to eq(different_user)
        end
      end

      context "when adding custom fields to topic via the `topic_custom_fields` param" do
        it "returns 400 when no custom fields are permitted" do
          sign_in(user)

          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 title: "this is the test title for the topic",
                 category: category.id,
                 topic_custom_fields: {
                   xyz: "abc",
                   abc: "xyz",
                 },
               }

          expect(response.status).to eq(400)
          expect(Topic.last.custom_fields).to eq({})
        end

        context "when custom fields has been permitted" do
          fab!(:plugin) do
            plugin = Plugin::Instance.new
            plugin.register_editable_topic_custom_field(:xyz)
            plugin.register_editable_topic_custom_field(:abc, staff_only: true)
            plugin
          end

          it "returns 400 when a non-staff user adds a staff-only custom field" do
            sign_in(user)

            post "/posts.json",
                 params: {
                   raw: "this is the test content",
                   title: "this is the test title for the topic",
                   category: category.id,
                   topic_custom_fields: {
                     abc: "xyz",
                   },
                 }

            expect(response.status).to eq(400)
            expect(Topic.last.custom_fields).to eq({})
          end

          it "adds topic custom fields permitted for non-staff users" do
            sign_in(user)

            post "/posts.json",
                 params: {
                   raw: "this is the test content",
                   title: "this is the test title for the topic",
                   category: category.id,
                   topic_custom_fields: {
                     xyz: "abc",
                   },
                 }

            expect(response.status).to eq(200)
            expect(Topic.last.custom_fields).to eq({ "xyz" => "abc" })
          end

          it "adds permitted topic custom fields through the deprecated meta_data parameter" do
            sign_in(user)

            post "/posts.json",
                 params: {
                   raw: "this is the test content",
                   title: "this is the test title for the topic",
                   category: category.id,
                   meta_data: {
                     xyz: "abc",
                   },
                 }

            expect(response.status).to eq(200)
            expect(Topic.last.custom_fields).to eq({ "xyz" => "abc" })
          end

          it "adds topic custom fields permitted for staff and public users" do
            sign_in(Fabricate(:admin))

            post "/posts.json",
                 params: {
                   raw: "this is the test content",
                   title: "this is the test title for the topic",
                   category: category.id,
                   topic_custom_fields: {
                     xyz: "abc",
                     abc: "xyz",
                   },
                 }

            expect(response.status).to eq(200)
            expect(Topic.last.custom_fields).to eq({ "xyz" => "abc", "abc" => "xyz" })
          end
        end
      end

      it "can create an uncategorized topic" do
        title = "this is the test title for the topic"

        expect do
          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 title: title,
                 category: "",
               }

          expect(response.status).to eq(200)
        end.to change { Topic.count }.by(1)

        topic = Topic.last

        expect(topic.title).to eq(title.capitalize)
        expect(topic.category_id).to eq(SiteSetting.uncategorized_category_id)
      end

      it "can create a reply to a post" do
        topic = Fabricate(:private_message_post, user: user).topic
        post_2 = Fabricate(:private_message_post, user: user, topic: topic)

        post "/posts.json",
             params: {
               raw: "this is the test content",
               topic_id: topic.id,
               reply_to_post_number: post_2.post_number,
               image_sizes: {
                 width: "100",
                 height: "200",
               },
             }

        expect(response.status).to eq(200)

        new_post = Post.last
        topic = new_post.topic

        expect(new_post.user).to eq(user)
        expect(new_post.raw).to eq("this is the test content")
        expect(new_post.reply_to_post_number).to eq(post_2.post_number)

        job_args = Jobs::ProcessPost.jobs.first["args"].first

        expect(job_args["image_sizes"]).to eq("width" => "100", "height" => "200")
      end

      it "creates a private post" do
        user_2 = Fabricate(:user)
        user_3 = Fabricate(:user, username: "foo_bar")

        # In certain edge cases, it's possible to end up with a username
        # containing characters that would normally fail to validate
        user_4 = Fabricate(:user, username: "Iyi_Iyi")
        user_4.update_attribute(:username, "İyi_İyi")
        user_4.update_attribute(:username_lower, "İyi_İyi".downcase)

        post "/posts.json",
             params: {
               raw: "this is the test content",
               archetype: "private_message",
               title: "this is some post",
               target_recipients: "#{user_2.username},Foo_Bar,İyi_İyi",
             }

        expect(response.status).to eq(200)

        new_post = Post.last
        new_topic = Topic.last

        expect(new_post.user).to eq(user)
        expect(new_topic.private_message?).to eq(true)
        expect(new_topic.allowed_users).to contain_exactly(user, user_2, user_3, user_4)
      end

      context "when target_recipients not provided" do
        it "errors when creating a private post" do
          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 archetype: "private_message",
                 title: "this is some post",
                 target_recipients: "",
               }

          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to include(
            I18n.t("activerecord.errors.models.topic.attributes.base.no_user_selected"),
          )
        end
      end

      context "when topic_id is set" do
        fab!(:topic)

        it "errors when creating a private post" do
          user_2 = Fabricate(:user)

          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 archetype: "private_message",
                 title: "this is some post",
                 target_recipients: user_2.username,
                 topic_id: topic.id,
               }

          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to include(I18n.t("create_pm_on_existing_topic"))
        end
      end

      context "with errors" do
        it "does not succeed" do
          post "/posts.json", params: { raw: "test" }
          expect(response).not_to be_successful
          expect(response.status).to eq(422)
        end

        it "triggers flag_linked_posts_as_spam when the post creator returns spam" do
          SiteSetting.newuser_spam_host_threshold = 1
          sign_in(Fabricate(:user, trust_level: TrustLevel[0]))

          post "/posts.json",
               params: {
                 raw:
                   "this is the test content http://fakespamwebsite.com http://fakespamwebsite.com/spam http://fakespamwebsite.com/spammy",
                 title: "this is the test title for the topic",
               }

          expect(response.parsed_body["errors"]).to include(I18n.t(:spamming_host))
        end

        context "when allow_uncategorized_topics is false" do
          before { SiteSetting.allow_uncategorized_topics = false }

          it "cant create an uncategorized post" do
            post "/posts.json",
                 params: {
                   raw: "a new post with no category",
                   title: "a new post with no category",
                 }
            expect(response).not_to be_successful
          end

          context "as staff" do
            before { sign_in(admin) }

            it "cant create an uncategorized post" do
              post "/posts.json",
                   params: {
                     raw: "a new post with no category",
                     title: "a new post with no category",
                   }
              expect(response).not_to be_successful
            end
          end
        end
      end

      context "when topic is in slow mode" do
        fab!(:slow_topic) { Fabricate(:topic, slow_mode_seconds: 86_400) }

        it "enforces slow mode cooldown and group restrictions with specific error messages" do
          freeze_time do
            post "/posts.json",
                 params: {
                   raw: "this is the first reply in slow mode",
                   topic_id: slow_topic.id,
                   auto_track: false,
                 }

            expect(response.status).to eq(200)

            post "/posts.json",
                 params: {
                   raw: "this is the second reply in slow mode bypassing",
                   topic_id: slow_topic.id,
                   auto_track: false,
                 }

            expect(response.status).to eq(422)
            expect(response.parsed_body["errors"]).to include(
              I18n.t(:slow_mode_enabled, time: RateLimiter.time_left(86_400)),
            )
          end

          allowed_group = Fabricate(:group)
          TopicSlowMode.create!(topic: slow_topic, allowed_group_ids: [allowed_group.id])

          post "/posts.json",
               params: {
                 raw: "replying while restricted to another group",
                 topic_id: slow_topic.id,
               }

          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to include(
            I18n.t("slow_mode.restricted_groups", groups: allowed_group.name),
          )
        end

        it "does not create a TopicUser record when auto_track is false" do
          post "/posts.json",
               params: {
                 raw: "this is a reply with auto_track false",
                 topic_id: slow_topic.id,
                 auto_track: false,
               }

          expect(response.status).to eq(200)
          expect(TopicUser.find_by(user: user, topic: slow_topic)).to be_nil
        end
      end

      context "when `enable_user_status` site setting is enabled" do
        fab!(:user_to_mention, :user)

        before { SiteSetting.enable_user_status = true }

        it "does not return mentioned users when `enable_user_status` site setting is disabled" do
          SiteSetting.enable_user_status = false

          post "/posts.json",
               params: {
                 raw: "I am mentioning @#{user_to_mention.username}",
                 topic_id: topic.id,
               }

          expect(response.status).to eq(200)

          json = response.parsed_body

          expect(json["mentioned_users"]).to eq(nil)
        end

        it "returns mentioned users" do
          user_to_mention.set_status!("off to dentist", "tooth")

          post "/posts.json",
               params: {
                 raw: "I am mentioning @#{user_to_mention.username}",
                 topic_id: topic.id,
               }

          expect(response.status).to eq(200)
          json = response.parsed_body
          expect(json["mentioned_users"].length).to be(1)

          mentioned_user = json["mentioned_users"][0]
          expect(mentioned_user["id"]).to be(user_to_mention.id)
          expect(mentioned_user["name"]).to eq(user_to_mention.name)
          expect(mentioned_user["username"]).to eq(user_to_mention.username)

          status = mentioned_user["status"]
          expect(status).to be_present
          expect(status["emoji"]).to eq(user_to_mention.user_status.emoji)
          expect(status["description"]).to eq(user_to_mention.user_status.description)
        end

        it "returns an empty list of mentioned users if nobody was mentioned" do
          post "/posts.json", params: { raw: "No mentions here", topic_id: topic.id }

          expect(response.status).to eq(200)
          expect(response.parsed_body["mentioned_users"].length).to be(0)
        end

        it "returns an empty list of mentioned users if an nonexistent user was mentioned" do
          post "/posts.json", params: { raw: "Mentioning a @stranger", topic_id: topic.id }

          expect(response.status).to eq(200)
          expect(response.parsed_body["mentioned_users"].length).to be(0)
        end
      end
    end

    context "with topic unlisting" do
      context "when logged in as staff" do
        before { sign_in(admin) }

        it "creates an unlisted topic" do
          expect do
            post "/posts.json",
                 params: {
                   raw: "this is the test content",
                   title: "this is the test title for the topic",
                   unlist_topic: true,
                 }
          end.to change { Topic.count }.by(1)

          expect(response.status).to eq(200)
          expect(Topic.find(response.parsed_body["topic_id"]).visible).to eq(false)
        end
      end

      context "when logged in as a non-staff user" do
        before { sign_in(user) }

        it "prevents creation of an unlisted topic" do
          expect do
            post "/posts.json",
                 params: {
                   raw: "this is the test content",
                   title: "this is the test title for the topic",
                   unlist_topic: true,
                 }
          end.not_to change { Topic.count }

          expect(response.status).to eq(422)
          expect(response.parsed_body["errors"]).to include(
            I18n.t("activerecord.errors.models.topic.attributes.base.unable_to_unlist"),
          )
        end

        context "with apply_modifier" do
          it "can modify groups" do
            plugin = Plugin::Instance.new
            modifier = :mentionable_groups
            proc = Proc.new { Group.all }
            DiscoursePluginRegistry.register_modifier(plugin, modifier, &proc)

            expect(Group.mentionable(user)).to eq(Group.all)
          ensure
            DiscoursePluginRegistry.unregister_modifier(plugin, modifier, &proc)
          end
        end
      end
    end

    describe "shared draft" do
      fab!(:destination_category, :category)

      it "returns an error for regular users" do
        post "/posts.json",
             params: {
               raw: "this is the shared draft content",
               title: "this is the shared draft title",
               category: destination_category.id,
               shared_draft: "true",
             }
        expect(response).not_to be_successful
      end

      describe "as a staff user" do
        before { sign_in(moderator) }

        it "returns an error when no shared draft category exists" do
          post "/posts.json",
               params: {
                 raw: "this is the shared draft content",
                 title: "this is the shared draft title",
                 category: destination_category.id,
                 shared_draft: "true",
               }
          expect(response).not_to be_successful
        end

        context "with a shared category" do
          fab!(:shared_category, :category)
          before { SiteSetting.shared_drafts_category = shared_category.id }

          it "creates a shared draft when the shared draft category exists" do
            post "/posts.json",
                 params: {
                   raw: "this is the shared draft content",
                   title: "this is the shared draft title",
                   category: destination_category.id,
                   shared_draft: "true",
                 }
            expect(response.status).to eq(200)
            result = response.parsed_body
            topic = Topic.find(result["topic_id"])
            expect(topic.category_id).to eq(shared_category.id)
            expect(topic.shared_draft.category_id).to eq(destination_category.id)
          end

          it "accepts boolean true for shared_draft parameter" do
            post "/posts.json",
                 params: {
                   raw: "this is the shared draft content",
                   title: "this is the shared draft title with boolean",
                   category: destination_category.id,
                   shared_draft: true,
                 }.to_json,
                 headers: {
                   "CONTENT_TYPE" => "application/json",
                 }
            expect(response.status).to eq(200)
            result = response.parsed_body
            topic = Topic.find(result["topic_id"])
            expect(topic.category_id).to eq(shared_category.id)
            expect(topic.shared_draft.category_id).to eq(destination_category.id)
          end
        end
      end
    end

    describe "warnings" do
      fab!(:user_2) { Fabricate(:user, refresh_auto_groups: true) }

      context "as a staff user" do
        before { sign_in(admin) }

        it "marks the topic as a warning" do
          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 archetype: "private_message",
                 title: "this is some post",
                 target_recipients: user_2.username,
                 is_warning: true,
               }

          expect(response.status).to eq(200)

          new_topic = Topic.last

          expect(new_topic.title).to eq("This is some post")
          expect(new_topic.is_official_warning?).to eq(true)
        end

        it "accepts string 'true' for is_warning parameter" do
          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 archetype: "private_message",
                 title: "this is some post with string param",
                 target_recipients: user_2.username,
                 is_warning: "true",
               }

          expect(response.status).to eq(200)
          expect(Topic.last.is_official_warning?).to eq(true)
        end

        it "removes the topic's warning status" do
          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 archetype: "private_message",
                 title: "this is some post",
                 target_recipients: user_2.username,
                 is_warning: false,
               }

          expect(response.status).to eq(200)

          new_topic = Topic.last

          expect(new_topic.title).to eq("This is some post")
          expect(new_topic.is_official_warning?).to eq(false)
        end
      end

      context "as a normal user" do
        it "rejects marking the topic as a warning" do
          sign_in(user)
          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 archetype: "private_message",
                 title: "this is some post",
                 target_recipients: user_2.username,
                 is_warning: true,
               }

          expect(response.status).to eq(200)

          new_topic = Topic.last

          expect(new_topic.title).to eq("This is some post")
          expect(new_topic.is_official_warning?).to eq(false)
        end
      end
    end

    context "with topic bump" do
      shared_examples "it works" do
        it "skips topic bumping when requested" do
          original_bumped_at = 1.day.ago
          topic = Fabricate(:topic, bumped_at: original_bumped_at)

          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 topic_id: topic.id,
                 no_bump: true,
               }

          expect(response.status).to eq(200)
          expect(topic.reload.bumped_at).to eq_time(original_bumped_at)
        end

        it "accepts string 'true' for no_bump parameter" do
          original_bumped_at = 1.day.ago
          topic = Fabricate(:topic, bumped_at: original_bumped_at)

          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 topic_id: topic.id,
                 no_bump: "true",
               }

          expect(response.status).to eq(200)
          expect(topic.reload.bumped_at).to eq_time(original_bumped_at)
        end

        it "creates the post and bumps the topic" do
          post "/posts.json", params: { raw: "this is the test content", topic_id: topic.id }

          expect(response.status).to eq(200)
          expect(topic.reload.bumped_at).to eq_time(topic.posts.last.created_at)
        end
      end

      context "with admins" do
        before { sign_in(admin) }

        include_examples "it works"
      end

      context "with moderators" do
        before { sign_in(moderator) }

        include_examples "it works"
      end

      context "with TL4 users" do
        fab!(:trust_level_4)

        before { sign_in(trust_level_4) }

        include_examples "it works"
      end

      context "with users" do
        fab!(:topic)

        it "returns an error for user" do
          sign_in(Fabricate(:user))
          post "/posts.json",
               params: {
                 raw: "this is the test content",
                 topic_id: topic.id,
                 no_bump: true,
               }
          expect(response.status).to eq(400)
        end
      end
    end

    context "with featured links" do
      it "allows to create topics with featured links" do
        sign_in(user_trust_level_1)

        post "/posts.json",
             params: {
               title: "this is the test title for the topic",
               raw: "this is the test content",
               featured_link: "https://discourse.org",
             }

        expect(response.status).to eq(200)
      end

      it "doesn't allow TL0 users to create topics with featured links" do
        sign_in(user_trust_level_0)

        post "/posts.json",
             params: {
               title: "this is the test title for the topic",
               raw: "this is the test content",
               featured_link: "https://discourse.org",
             }

        expect(response.status).to eq(422)
      end

      it "reports when featured links are disabled site-wide" do
        SiteSetting.topic_featured_link_enabled = false
        sign_in(user_trust_level_1)

        post "/posts.json",
             params: {
               title: "this is the test title for the topic",
               raw: "this is the test content",
               featured_link: "https://discourse.org",
             }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          "Featured links are disabled on this site.",
        )
      end

      it "reports when the category disallows featured links" do
        category = Fabricate(:category, topic_featured_link_allowed: false)
        sign_in(user_trust_level_1)

        post "/posts.json",
             params: {
               title: "this is the test title for the topic",
               raw: "this is the test content",
               featured_link: "https://discourse.org",
               category: category.id,
             }

        expect(response.status).to eq(422)
        expect(response.parsed_body["errors"]).to contain_exactly(
          "Featured Link is not allowed in this category.",
        )
      end
    end

    it "cooks an unrecognized image size suffix in bounded time" do
      sign_in(user_trust_level_0)
      numbers = "1" * 800
      raw = "![a|#{numbers}x#{numbers},](https://example.com/image.png)"

      # Warm up the JS context so the measurement only covers cooking.
      PrettyText.cook("warmup")

      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      post "/posts.json", params: { raw: raw, topic_id: post_by_user.topic_id }
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

      expect(response.status).to eq(200)
      expect(elapsed).to be < 2, "request took #{elapsed.round(2)}s to cook"
    end

    context "when notification emails include previous replies" do
      fab!(:whisper_group, :group)
      fab!(:whisper_author) { Fabricate(:user, refresh_auto_groups: true) }
      fab!(:whisperer_watcher) do
        Fabricate(:user, last_seen_at: 1.day.ago, refresh_auto_groups: true)
      end
      fab!(:watching_moderator) do
        Fabricate(:moderator, last_seen_at: 1.day.ago, refresh_auto_groups: true)
      end
      fab!(:watched_topic) { Fabricate(:post, user: user).topic }

      before do
        NotificationEmailer.enable
        Jobs.run_immediately!
        whisper_group.add(whisper_author)
        whisper_group.add(whisperer_watcher)
        SiteSetting.whispers_allowed_groups = whisper_group.id.to_s

        [whisperer_watcher, watching_moderator].each do |watcher|
          TopicUser.change(
            watcher.id,
            watched_topic.id,
            notification_level: TopicUser.notification_levels[:watching],
          )
          watcher.user_option.update!(
            email_previous_replies: UserOption.previous_replies_type[:always],
          )
        end
      end

      it "includes previous whispers only in email to allowed recipients" do
        sign_in(whisper_author)
        post "/posts.json",
             params: {
               raw: "this whisper must stay private",
               topic_id: watched_topic.id,
               whisper: true,
             }
        expect(response.status).to eq(200)
        whisper = Post.find(response.parsed_body["id"])

        sign_out
        sign_in(user)
        post "/posts.json",
             params: {
               raw: "this is a regular reply",
               topic_id: watched_topic.id,
               reply_to_post_number: 1,
             }
        expect(response.status).to eq(200)

        moderator_email =
          ActionMailer::Base.deliveries.find do |mail|
            mail.to == [watching_moderator.email] &&
              mail.text_part.body.to_s.include?("this is a regular reply")
          end
        expect(moderator_email).to be_present
        expect(moderator_email.text_part.body.to_s).not_to include(whisper.raw)
        expect(moderator_email.html_part.body.to_s).not_to include(
          whisper.raw,
          whisper_author.username,
        )

        whisperer_email =
          ActionMailer::Base.deliveries.find do |mail|
            mail.to == [whisperer_watcher.email] &&
              mail.text_part.body.to_s.include?("this is a regular reply")
          end
        expect(whisperer_email).to be_present
        expect(whisperer_email.text_part.body.to_s).to include(whisper.raw)
        expect(whisperer_email.html_part.body.to_s).to include(whisper.raw, whisper_author.username)
      end
    end
  end
end
