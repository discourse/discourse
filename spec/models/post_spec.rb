# frozen_string_literal: true

RSpec.describe Post do
  fab!(:coding_horror) { Fabricate(:coding_horror, refresh_auto_groups: true) }

  let(:upload_path) { Discourse.store.upload_path }

  before { Oneboxer.stubs :onebox }

  it_behaves_like "it has custom fields"

  it { is_expected.to have_many(:reviewables).dependent(:destroy) }

  describe ".secured" do
    fab!(:user)
    fab!(:topic)
    fab!(:post) { Fabricate(:post, topic: topic) }
    fab!(:reply) { Fabricate(:post, topic: topic, reply_to_post_number: post.post_number) }
    fab!(:hidden_reply) do
      Fabricate(:post, topic: topic, hidden: true, reply_to_post_number: post.post_number)
    end
    fab!(:deleted_reply) do
      Fabricate(:post, topic: topic, deleted_at: Time.current, deleted_by_id: user.id)
    end

    it "adds visibility rules without erasing incoming conditions or restoring deleted posts" do
      guardian = user.guardian
      expect(Post.where(id: [reply.id, hidden_reply.id]).secured(guardian)).to contain_exactly(
        reply,
      )
      expect(Post.secured(guardian).where(topic_id: topic.id)).to contain_exactly(post, reply)
      expect(Post.with_deleted.secured(guardian).where(topic_id: topic.id)).to contain_exactly(
        post,
        reply,
      )
      expect(Post.secured(guardian).with_deleted.where(topic_id: topic.id)).to contain_exactly(
        post,
        reply,
      )

      user.update!(trust_level: TrustLevel[4])
      expect(Post.secured(user.guardian).where(topic_id: topic.id)).to contain_exactly(post, reply)
      expect(Post.with_deleted.secured(user.guardian).where(topic_id: topic.id)).to contain_exactly(
        post,
        reply,
        deleted_reply,
      )
      expect(Post.secured(user.guardian).with_deleted.where(topic_id: topic.id)).to contain_exactly(
        post,
        reply,
        deleted_reply,
      )
    end

    it "composes with associations, limits, aggregates, subqueries, and OR" do
      guardian = user.guardian
      PostReply.create!(post: post, reply: reply)
      PostReply.create!(post: post, reply: hidden_reply)
      expect(post.replies.secured(guardian)).to contain_exactly(reply)
      expect(topic.posts.secured(guardian).order(:post_number).limit(2).pluck(:id)).to eq(
        [post.id, reply.id],
      )
      expect(topic.posts.secured(guardian).count).to eq(2)
      expect(Post.where(id: topic.posts.secured(guardian).select(:id))).to contain_exactly(
        post,
        reply,
      )
      expect(
        Post.where(id: post.id).secured(guardian).or(Post.where(id: reply.id).secured(guardian)),
      ).to contain_exactly(post, reply)
    end

    it "merges into a foreign-root relation without losing the deletion rule" do
      visible_bookmark = Fabricate(:bookmark, user: user, bookmarkable: reply)
      Fabricate(:bookmark, user: user, bookmarkable: hidden_reply)
      Fabricate(:bookmark, user: user, bookmarkable: deleted_reply)
      bookmarks =
        user.bookmarks.joins(
          "INNER JOIN posts ON posts.id = bookmarks.bookmarkable_id AND bookmarks.bookmarkable_type = 'Post'",
        )
      expect(bookmarks.merge(Post.secured(user.guardian).with_deleted)).to contain_exactly(
        visible_bookmark,
      )
    end

    it "accepts nil as anonymous and leaves an admin's input relation unchanged" do
      expect(Post.where(topic_id: topic.id).secured(nil).pluck(:id)).to match_array(
        Post.where(topic_id: topic.id).secured(Guardian.new).pluck(:id),
      )
      admin = Fabricate(:admin)
      scope = Post.with_deleted.where(id: [post.id, deleted_reply.id])
      expect(scope.secured(admin.guardian).to_sql).to eq(scope.to_sql)
      expect(scope.secured(admin.guardian)).to contain_exactly(post, deleted_reply)
      expect(Post.secured(admin.guardian).where(id: deleted_reply.id)).to be_empty
    end

    it "adds no topic joins and memoizes guardian lookups across relation construction" do
      SiteSetting.enable_category_group_moderation = true
      group = Fabricate(:group, users: [user])
      Fabricate(:category_moderation_group, category: topic.category, group: group)
      guardian = user.guardian
      cold_queries = track_sql_queries { Post.secured(guardian).to_sql }
      warm_queries = track_sql_queries { 3.times { Post.secured(guardian).to_sql } }
      expect(cold_queries.size).to be <= 10
      expect(warm_queries).to be_empty
      expect(Post.secured(guardian).to_sql).not_to match(/JOIN "topics"|LEFT OUTER JOIN/)
    end
  end

  describe "Guardian#filter_visible_posts with a topic" do
    fab!(:user)
    fab!(:post) { Fabricate(:post, user: user) }
    fab!(:other_post, :post)

    it "authorizes and constrains the supplied topic while retaining incoming conditions" do
      guardian = user.guardian
      expect(guardian.filter_visible_posts(Post.all, topic: post.topic)).to contain_exactly(post)
      expect(
        guardian.filter_visible_posts(Post.where(id: other_post.id), topic: post.topic),
      ).to be_empty
      private_topic =
        Fabricate(:topic, category: Fabricate(:private_category, group: Fabricate(:group)))
      Fabricate(:post, topic: private_topic)
      expect(guardian.filter_visible_posts(Post.all, topic: private_topic)).to be_empty
      admin = Fabricate(:admin)
      expect(admin.guardian.filter_visible_posts(Post.all, topic: post.topic)).to contain_exactly(
        post,
      )
    end

    it "fails closed for an explicit nil topic but authorizes all topics when omitted" do
      [user.guardian, Fabricate(:admin).guardian, Guardian.new].each do |guardian|
        scope = Post.where(id: [post.id, other_post.id])
        expect(guardian.filter_visible_posts(scope, topic: nil)).to be_empty
        expect(guardian.filter_visible_posts(scope)).to contain_exactly(post, other_post)
      end
    end

    it "preserves deletion authorization in both scope orders" do
      post.trash!(user)
      guardian = user.guardian
      expect(guardian.filter_visible_posts(Post.with_deleted, topic: post.topic)).to be_empty
      expect(guardian.filter_visible_posts(Post.all, topic: post.topic).with_deleted).to be_empty
      user.update!(trust_level: TrustLevel[4])
      expect(
        user.guardian.filter_visible_posts(Post.with_deleted, topic: post.topic),
      ).to contain_exactly(post)
    end

    it "fails closed for unsaved or dirty supplied topics" do
      topic = post.topic
      topic.category_id = other_post.topic.category_id + 1000
      expect(user.guardian.filter_visible_posts(Post.all, topic: topic)).to be_empty
      expect(user.guardian.filter_visible_posts(Post.all, topic: Topic.new)).to be_empty
    end
  end

  describe "#reply_ids visibility" do
    it "treats nil as anonymous and retains the author's and moderator's hidden descendants" do
      parent = Fabricate(:post)
      hidden_reply = Fabricate(:post, topic: parent.topic, hidden: true)
      visible_reply = Fabricate(:post, topic: parent.topic)
      PostReply.create!(post: parent, reply: hidden_reply)
      PostReply.create!(post: parent, reply: visible_reply)
      expect(parent.reply_ids).to eq([{ id: visible_reply.id, level: 1 }])
      expect(parent.reply_ids(Guardian.new)).to eq(parent.reply_ids)
      [hidden_reply.user, Fabricate(:moderator)].each do |viewer|
        expect(parent.reply_ids(viewer.guardian)).to eq(
          [{ id: hidden_reply.id, level: 1 }, { id: visible_reply.id, level: 1 }],
        )
      end
    end
  end

  describe ".with_visible_post_types" do
    it "retains the type-only contract without authorizing topic or post state" do
      private_topic =
        Fabricate(:topic, category: Fabricate(:private_category, group: Fabricate(:group)))
      posts =
        Post.types.values.map do |post_type|
          Fabricate(
            :post,
            topic: private_topic,
            post_type: post_type,
            hidden: true,
            deleted_at: Time.current,
          )
        end
      guardian = Guardian.new
      expected =
        posts.select { |candidate| Topic.visible_post_types(nil).include?(candidate.post_type) }
      expect(
        Post.with_deleted.where(id: posts.map(&:id)).with_visible_post_types(guardian),
      ).to match_array(expected)
      expect(Post.with_deleted.where(id: posts.map(&:id)).secured(guardian)).to be_empty
    end
  end

  describe "#hidden_reasons" do
    context "when verifying enum sequence" do
      it "'flag_threshold_reached' should be at 1st position" do
        expect(described_class.hidden_reasons[:flag_threshold_reached]).to eq(1)
      end

      it "'flagged_by_tl3_user' should be at 4th position" do
        expect(described_class.hidden_reasons[:flagged_by_tl3_user]).to eq(4)
      end
    end
  end

  describe "#types" do
    context "when verifying enum sequence" do
      it "'regular' should be at 1st position" do
        expect(described_class.types[:regular]).to eq(1)
      end

      it "'whisper' should be at 4th position" do
        expect(described_class.types[:whisper]).to eq(4)
      end
    end
  end

  describe "#cook_methods" do
    context "when verifying enum sequence" do
      it "'regular' should be at 1st position" do
        expect(described_class.cook_methods[:regular]).to eq(1)
      end

      it "'email' should be at 3rd position" do
        expect(described_class.cook_methods[:email]).to eq(3)
      end
    end
  end

  describe ".count_words" do
    it "counts words using the post word-counting rules" do
      expect(described_class.count_words("hello, world! Здравствуйте 123_456")).to eq(4)
    end
  end

  # Help us build a post with a raw body
  def post_with_body(body, user = nil)
    args = post_args.merge(raw: body)
    args[:user] = user if user.present?
    Fabricate.build(:post, args)
  end

  it { is_expected.to validate_presence_of :raw }
  it { is_expected.to validate_length_of(:edit_reason).is_at_most(Post::MAX_EDIT_REASON_LENGTH) }

  it "rejects oversized edit reasons when validations are skipped" do
    post = Fabricate(:post)
    post.edit_reason = "a" * (Post::MAX_EDIT_REASON_LENGTH + 1)

    expect(post.save(validate: false)).to be_falsey
    expect(post.errors.full_messages).to include(
      "Edit reason is too long (maximum is #{Post::MAX_EDIT_REASON_LENGTH} characters)",
    )
  end

  # Min/max body lengths, respecting padding
  it { is_expected.not_to allow_value("x").for(:raw) }
  it { is_expected.not_to allow_value("x" * (SiteSetting.max_post_length + 1)).for(:raw) }
  it { is_expected.not_to allow_value((" " * SiteSetting.min_post_length) + "x").for(:raw) }

  it { is_expected.to rate_limit }

  describe "posting rate limits" do
    fab!(:first_post, :post)
    fab!(:other_first_post, :post)

    before do
      freeze_time
      RateLimiter.enable
      SiteSetting.rate_limit_create_post = 5
      SiteSetting.rate_limit_new_user_create_post = 30
    end

    it "allows a first-day interactive bot to post again after one second, but not immediately" do
      bot = Fabricate(:bot, interactive_bot: true, trust_level: TrustLevel[1])
      create_post(user: bot, topic: first_post.topic)

      expect { create_post(user: bot, topic: first_post.topic) }.to raise_error(
        RateLimiter::LimitExceeded,
      ) { |error| expect(error.available_in).to eq(1) }

      freeze_time 1.second.from_now
      expect(create_post(user: bot, topic: first_post.topic)).to be_persisted
    end

    it "also enforces the interval when creating bot replies without validations" do
      bot = Fabricate(:bot, interactive_bot: true, trust_level: TrustLevel[1])
      create_post(user: bot, topic: first_post.topic, skip_validations: true)

      expect {
        create_post(user: bot, topic: first_post.topic, skip_validations: true)
      }.to raise_error(RateLimiter::LimitExceeded) { |error| expect(error.available_in).to eq(1) }
    end

    it "keeps the 30-second first-day interval for humans and non-interactive bots" do
      authors = %i[user bot].map { |fabricator| Fabricate(fabricator, trust_level: TrustLevel[1]) }
      authors.each { |author| create_post(user: author, topic: first_post.topic) }

      freeze_time 1.second.from_now
      authors.each do |author|
        expect { create_post(user: author, topic: first_post.topic) }.to raise_error(
          RateLimiter::LimitExceeded,
        ) { |error| expect(error.available_in).to eq(29) }
      end
    end

    context "with an interactive bot on its first day" do
      let(:bot) { Fabricate(:bot, interactive_bot: true, trust_level: TrustLevel[1]) }

      it "uses the bot's daily quota instead of the first-day reply cap" do
        SiteSetting.tl1_max_replies_in_first_day = 1
        SiteSetting.max_interactive_bot_posts_per_day = 2
        create_post(user: bot, topic: first_post.topic)
        freeze_time 1.second.from_now
        expect(create_post(user: bot, topic: first_post.topic)).to be_persisted

        freeze_time 1.second.from_now
        expect { create_post(user: bot, topic: first_post.topic) }.to raise_error(
          RateLimiter::LimitExceeded,
        ) { |error| expect(error.type).to eq("interactive_bot_posts_per_day") }
      end

      it "allows consecutive and identical replies past human limits" do
        SiteSetting.unique_posts_mins = 5
        SiteSetting.max_consecutive_replies = 1
        raw = "Here is the help you requested."

        create_post(user: bot, topic: first_post.topic, raw: raw)
        freeze_time 1.second.from_now
        expect(
          create_post(user: bot, topic: first_post.topic, raw: "Follow-up reply."),
        ).to be_persisted
        freeze_time 1.second.from_now
        expect(create_post(user: bot, topic: other_first_post.topic, raw: raw)).to be_persisted
      end

      it "does not replenish the bot's daily quota when a post is destroyed" do
        SiteSetting.max_interactive_bot_posts_per_day = 1
        create_post(user: bot, topic: first_post.topic).destroy!

        freeze_time 1.second.from_now
        expect {
          create_post(user: bot, topic: first_post.topic, skip_validations: true)
        }.to raise_error(RateLimiter::LimitExceeded) do |error|
          expect(error.type).to eq("interactive_bot_posts_per_day")
        end
      end
    end
  end

  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  let(:topic) { Fabricate(:topic, user: user) }
  let(:post_args) { { user: topic.user, topic: topic } }

  describe "scopes" do
    describe "#by_newest" do
      it "returns posts ordered by created_at desc" do
        2.times { |t| Fabricate(:post, created_at: t.seconds.from_now) }
        expect(Post.by_newest.first.created_at).to be > Post.by_newest.last.created_at
      end
    end

    describe "#with_user" do
      it "gives you a user" do
        Fabricate(:post, user: Fabricate.build(:user))
        expect(Post.with_user.first.user).to be_a User
      end
    end
  end

  describe "revisions and deleting/recovery" do
    context "with a post without links" do
      let(:post) { Fabricate(:post, post_args) }

      before do
        post.trash!
        post.reload
      end

      it "doesn't create a new revision when deleted" do
        expect(post.revisions.count).to eq(0)
      end

      describe "recovery" do
        before do
          post.recover!
          post.reload
        end

        it "doesn't create a new revision when recovered" do
          expect(post.revisions.count).to eq(0)
        end
      end
    end

    context "with a post with links" do
      let(:post) { Fabricate(:post_with_external_links) }

      before do
        post.trash!
        post.reload
      end

      describe "recovery" do
        it "recreates the topic_link records" do
          TopicLink.expects(:extract_from).with(post)
          post.recover!
        end
      end
    end
  end

  context "with a post with notices" do
    let(:post) do
      post = Fabricate(:post, post_args)
      post.upsert_custom_fields(
        Post::NOTICE => {
          type: Post.notices[:returning_user],
          last_posted_at: 1.day.ago,
        },
      )
      post
    end

    it "clears its notice when trashed" do
      expect { post.trash! }.to change { post.custom_fields }.to({})
    end
  end

  describe "should_secure_uploads?" do
    let(:topic) { Fabricate(:topic) }
    let!(:post) { Fabricate(:post, topic: topic) }

    it "returns false if secure uploads is not enabled" do
      expect(post.should_secure_uploads?).to eq(false)
    end

    context "when secure uploads is enabled" do
      before do
        setup_s3
        SiteSetting.authorized_extensions = "pdf|png|jpg|csv"
        SiteSetting.secure_uploads = true
      end

      context "if login_required" do
        before { SiteSetting.login_required = true }

        it "returns true" do
          expect(post.should_secure_uploads?).to eq(true)
        end

        context "if secure_uploads_pm_only" do
          before { SiteSetting.secure_uploads_pm_only = true }

          it "returns false" do
            expect(post.should_secure_uploads?).to eq(false)
          end
        end
      end

      context "if the topic category is read_restricted" do
        let(:category) { Fabricate(:private_category, group: Fabricate(:group)) }

        before { topic.change_category_to_id(category.id) }

        it "returns true" do
          expect(post.should_secure_uploads?).to eq(true)
        end

        context "when the topic is deleted" do
          before do
            topic.trash!
            post.reload
          end

          it "returns true" do
            expect(post.should_secure_uploads?).to eq(true)
          end
        end

        context "if secure_uploads_pm_only" do
          before { SiteSetting.secure_uploads_pm_only = true }

          it "returns false" do
            expect(post.should_secure_uploads?).to eq(false)
          end
        end
      end

      context "if the post is in a PM topic" do
        let(:topic) { Fabricate(:private_message_topic) }

        it "returns true" do
          expect(post.should_secure_uploads?).to eq(true)
        end

        context "when the topic is deleted" do
          before { topic.trash! }

          it "returns true" do
            expect(post.should_secure_uploads?).to eq(true)
          end
        end

        context "if secure_uploads_pm_only" do
          before { SiteSetting.secure_uploads_pm_only = true }

          it "returns true" do
            expect(post.should_secure_uploads?).to eq(true)
          end
        end
      end
    end
  end

  describe "flagging helpers" do
    fab!(:post)
    fab!(:user) { coding_horror }
    fab!(:admin)

    it "is_flagged? is accurate" do
      PostActionCreator.off_topic(user, post)
      expect(post.reload.is_flagged?).to eq(true)

      PostActionDestroyer.destroy(user, post, :off_topic)
      expect(post.reload.is_flagged?).to eq(false)
    end

    it "is_flagged? is true if flag was deferred" do
      result = PostActionCreator.off_topic(user, post)
      result.reviewable.perform(admin, :ignore_and_do_nothing)
      expect(post.reload.is_flagged?).to eq(true)
    end

    it "is_flagged? is true if flag was cleared" do
      result = PostActionCreator.off_topic(user, post)
      result.reviewable.perform(admin, :disagree)
      expect(post.reload.is_flagged?).to eq(true)
    end

    it "reviewable_flag is nil when ignored" do
      result = PostActionCreator.spam(user, post)
      expect(post.reviewable_flag).to eq(result.reviewable)

      result.reviewable.perform(admin, :ignore_and_do_nothing)
      expect(post.reviewable_flag).to be_nil
    end

    it "reviewable_flag is nil when disagreed" do
      result = PostActionCreator.spam(user, post)
      expect(post.reviewable_flag).to eq(result.reviewable)

      result.reviewable.perform(admin, :disagree)
      expect(post.reload.reviewable_flag).to be_nil
    end
  end

  describe "maximum media embeds" do
    fab!(:newuser) { Fabricate(:user, trust_level: TrustLevel[0]) }
    let(:post_no_images) { Fabricate.build(:post, post_args.merge(user: newuser)) }
    let(:post_one_image) { post_with_body("![sherlock](http://bbc.co.uk/sherlock.jpg)", newuser) }
    let(:post_two_images) do
      post_with_body(
        "<img src='http://discourse.org/logo.png'> <img src='http://bbc.co.uk/sherlock.jpg'>",
        newuser,
      )
    end
    let(:post_with_avatars) do
      post_with_body(
        '<img alt="smiley" title=":smiley:" src="/assets/emoji/smiley.png" class="avatar"> <img alt="wink" title=":wink:" src="/assets/emoji/wink.png" class="avatar">',
        newuser,
      )
    end
    let(:post_with_favicon) do
      post_with_body('<img src="/images/favicons/discourse.png" class="favicon">', newuser)
    end
    let(:post_image_within_quote) do
      post_with_body('[quote]<img src="coolimage.png">[/quote]', newuser)
    end
    let(:post_image_within_code) do
      post_with_body('<code><img src="coolimage.png"></code>', newuser)
    end
    let(:post_image_within_pre) { post_with_body('<pre><img src="coolimage.png"></pre>', newuser) }
    let(:post_with_thumbnail) do
      post_with_body('<img src="/assets/emoji/smiley.png" class="thumbnail">', newuser)
    end
    let(:post_with_two_classy_images) do
      post_with_body(
        "<img src='http://discourse.org/logo.png' class='classy'> <img src='http://bbc.co.uk/sherlock.jpg' class='classy'>",
        newuser,
      )
    end
    let(:post_with_two_embedded_media) do
      post_with_body(
        '<video width="950" height="700" controls><source src="https://bbc.co.uk/news.mp4" type="video/mp4"></video><audio controls><source type="audio/mpeg" src="https://example.com/audio.mp3"></audio>',
        newuser,
      )
    end

    it "returns 0 images for an empty post" do
      expect(Fabricate.build(:post).embedded_media_count).to eq(0)
    end

    it "finds images from markdown" do
      expect(post_one_image.embedded_media_count).to eq(1)
    end

    it "finds images from HTML" do
      expect(post_two_images.embedded_media_count).to eq(2)
    end

    it "doesn't count avatars as images" do
      expect(post_with_avatars.embedded_media_count).to eq(0)
    end

    it "allows images by default" do
      expect(post_one_image).to be_valid
    end

    it "doesn't count favicons as images" do
      PrettyText.stubs(:cook).returns(post_with_favicon.raw)
      expect(post_with_favicon.embedded_media_count).to eq(0)
    end

    it "doesn't count thumbnails as images" do
      PrettyText.stubs(:cook).returns(post_with_thumbnail.raw)
      expect(post_with_thumbnail.embedded_media_count).to eq(0)
    end

    it "doesn't count allowlisted images" do
      Post.stubs(:allowed_image_classes).returns(["classy"])
      # I dislike this, but passing in a custom allowlist is hard
      PrettyText.stubs(:cook).returns(post_with_two_classy_images.raw)
      expect(post_with_two_classy_images.embedded_media_count).to eq(0)
    end

    it "counts video and audio as embedded media" do
      expect(post_with_two_embedded_media.embedded_media_count).to eq(2)
    end

    describe "embedded_media_allowed_groups" do
      it "doesn't allow users outside of `embedded_media_post_allowed_groups`" do
        SiteSetting.embedded_media_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
        post_one_image.user.change_trust_level!(3)
        expect(post_one_image).not_to be_valid
      end

      it "doesn't allow users outside of `embedded_media_post_allowed_groups` in a quote" do
        SiteSetting.embedded_media_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
        post_one_image.user.change_trust_level!(3)
        expect(post_image_within_quote).not_to be_valid
      end

      it "doesn't allow users outside of `embedded_media_post_allowed_groups` in code" do
        SiteSetting.embedded_media_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
        post_one_image.user.change_trust_level!(3)
        expect(post_image_within_code).not_to be_valid
      end

      it "doesn't allow users outside of `embedded_media_post_allowed_groups` in pre" do
        SiteSetting.embedded_media_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
        post_one_image.user.change_trust_level!(3)
        expect(post_image_within_pre).not_to be_valid
      end

      it "allows users who are in a group in `embedded_media_post_allowed_groups`" do
        SiteSetting.embedded_media_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
        post_one_image.user.change_trust_level!(4)
        expect(post_one_image).to be_valid
      end
    end

    context "with validation" do
      before { SiteSetting.newuser_max_embedded_media = 1 }

      context "with newuser" do
        it "allows a new user to post below the limit" do
          expect(post_one_image).to be_valid
        end

        it "doesn't allow more than the maximum number of images" do
          expect(post_two_images).not_to be_valid
        end

        it "doesn't allow more than the maximum number of embedded media items" do
          expect(post_with_two_embedded_media).not_to be_valid
        end

        it "doesn't allow a new user to edit their post to insert an image" do
          post_no_images.user.trust_level = TrustLevel[0]
          post_no_images.save
          expect {
            post_no_images.revise(post_no_images.user, raw: post_two_images.raw)
            post_no_images.reload
          }.not_to change(post_no_images, :raw)
        end
      end

      it "allows more images from a not-new account" do
        post_two_images.user.trust_level = TrustLevel[1]
        expect(post_two_images).to be_valid
      end
    end
  end

  describe "maximum attachments" do
    fab!(:newuser) { Fabricate(:user, trust_level: TrustLevel[0]) }
    let(:post_no_attachments) { Fabricate.build(:post, post_args.merge(user: newuser)) }
    let(:post_one_attachment) do
      post_with_body(
        "<a class='attachment' href='/#{upload_path}/1/2082985.txt'>file.txt</a>",
        newuser,
      )
    end
    let(:post_two_attachments) do
      post_with_body(
        "<a class='attachment' href='/#{upload_path}/2/20947092.log'>errors.log</a> <a class='attachment' href='/#{upload_path}/3/283572385.3ds'>model.3ds</a>",
        newuser,
      )
    end

    it "returns 0 attachments for an empty post" do
      expect(Fabricate.build(:post).attachment_count).to eq(0)
    end

    it "finds attachments from HTML" do
      expect(post_two_attachments.attachment_count).to eq(2)
    end

    context "with validation" do
      before { SiteSetting.newuser_max_attachments = 1 }

      context "with newuser" do
        it "allows a new user to post below the limit" do
          expect(post_one_attachment).to be_valid
        end

        it "doesn't allow more than the maximum" do
          expect(post_two_attachments).not_to be_valid
        end

        it "doesn't allow a new user to edit their post to insert an attachment" do
          post_no_attachments.user.trust_level = TrustLevel[0]
          post_no_attachments.save
          expect {
            post_no_attachments.revise(post_no_attachments.user, raw: post_two_attachments.raw)
            post_no_attachments.reload
          }.not_to change(post_no_attachments, :raw)
        end
      end

      it "allows more attachments from a not-new account" do
        post_two_attachments.user.trust_level = TrustLevel[1]
        expect(post_two_attachments).to be_valid
      end
    end
  end

  describe "links" do
    fab!(:newuser) { Fabricate(:user, trust_level: TrustLevel[0]) }
    let(:no_links) { post_with_body("hello world my name is evil trout", newuser) }
    let(:one_link) { post_with_body("[jlawr](http://www.imdb.com/name/nm2225369)", newuser) }
    let(:two_links) do
      post_with_body(
        "<a href='http://disneyland.disney.go.com/'>disney</a> <a href='http://reddit.com'>reddit</a>",
        newuser,
      )
    end
    let(:three_links) do
      post_with_body(
        "http://discourse.org and http://discourse.org/another_url and http://www.imdb.com/name/nm2225369",
        newuser,
      )
    end

    describe "raw_links" do
      it "returns a blank collection for a post with no links" do
        expect(no_links.raw_links).to be_blank
      end

      it "finds a link within markdown" do
        expect(one_link.raw_links).to eq(["http://www.imdb.com/name/nm2225369"])
      end

      it "can find two links from html" do
        expect(two_links.raw_links).to eq(%w[http://disneyland.disney.go.com/ http://reddit.com])
      end

      it "can find three links without markup" do
        expect(three_links.raw_links).to eq(
          %w[
            http://discourse.org
            http://discourse.org/another_url
            http://www.imdb.com/name/nm2225369
          ],
        )
      end
    end

    describe "linked_hosts" do
      it "returns blank with no links" do
        expect(no_links.linked_hosts).to be_blank
      end

      it "returns the host and a count for links" do
        expect(two_links.linked_hosts).to eq("disneyland.disney.go.com" => 1, "reddit.com" => 1)
      end

      it "counts multiple links on the same host correctly" do
        expect(three_links.linked_hosts).to eq("discourse.org" => 1, "www.imdb.com" => 1)
      end
    end

    describe "total host usage" do
      it "has none for a regular post" do
        expect(no_links.total_hosts_usage).to be_blank
      end

      context "with a previous host" do
        let(:another_disney_link) do
          post_with_body(
            "[radiator springs](http://disneyland.disney.go.com/disney-california-adventure/radiator-springs-racers/)",
            newuser,
          )
        end

        before do
          another_disney_link.save
          TopicLink.extract_from(another_disney_link)
        end

        it "contains the new post's links, PLUS the previous one" do
          expect(two_links.total_hosts_usage).to eq(
            "disneyland.disney.go.com" => 2,
            "reddit.com" => 1,
          )
        end
      end
    end
  end

  describe "maximums" do
    fab!(:newuser) { Fabricate(:user, trust_level: TrustLevel[0]) }
    let(:post_one_link) do
      post_with_body("[sherlock](http://www.bbc.co.uk/programmes/b018ttws)", newuser)
    end
    let(:post_onebox) { post_with_body("http://www.google.com", newuser) }
    let(:post_code_link) { post_with_body("<code>http://www.google.com</code>", newuser) }
    let(:post_two_links) do
      post_with_body(
        "<a href='http://discourse.org'>discourse</a> <a href='http://twitter.com'>twitter</a>",
        newuser,
      )
    end
    let(:post_with_mentions) do
      post_with_body("hello @#{newuser.username} how are you doing?", newuser)
    end

    it "returns 0 links for an empty post" do
      expect(Fabricate.build(:post).link_count).to eq(0)
    end

    it "returns 0 links for a post with mentions" do
      expect(post_with_mentions.link_count).to eq(0)
    end

    it "finds links from markdown" do
      expect(post_one_link.link_count).to eq(1)
    end

    it "finds links from HTML" do
      expect(post_two_links.link_count).to eq(2)
    end

    context "with validation" do
      before { SiteSetting.newuser_max_links = 1 }

      context "with newuser" do
        it "returns true when within the amount of links allowed" do
          expect(post_one_link).to be_valid
        end

        it "doesn't allow more links than allowed" do
          expect(post_two_links).not_to be_valid
        end
      end

      it "allows multiple links for basic accounts" do
        post_two_links.user.trust_level = TrustLevel[1]
        expect(post_two_links).to be_valid
      end

      context "when posting links is limited to certain TL groups" do
        it "considers oneboxes links" do
          SiteSetting.post_links_allowed_groups = Group::AUTO_GROUPS[:trust_level_3]
          post_onebox.user.change_trust_level!(TrustLevel[2])
          expect(post_onebox).not_to be_valid
        end

        it "considers links within code" do
          SiteSetting.post_links_allowed_groups = Group::AUTO_GROUPS[:trust_level_3]
          post_onebox.user.change_trust_level!(TrustLevel[2])
          expect(post_code_link).not_to be_valid
        end

        it "doesn't allow allow links if user is not in allowed groups" do
          SiteSetting.post_links_allowed_groups = Group::AUTO_GROUPS[:trust_level_2]
          post_two_links.user.change_trust_level!(TrustLevel[1])
          expect(post_one_link).not_to be_valid
        end

        it "skips the check for allowlisted domains" do
          SiteSetting.allowed_link_domains = "www.bbc.co.uk"
          SiteSetting.post_links_allowed_groups = "12"
          post_two_links.user.change_trust_level!(TrustLevel[1])
          expect(post_one_link).to be_valid
        end
      end
    end
  end

  describe "@mentions" do
    context "with raw_mentions" do
      it "returns an empty array with no matches" do
        post = Fabricate.build(:post, post_args.merge(raw: "Hello Jake and Finn!"))
        expect(post.raw_mentions).to eq([])
      end

      it "returns lowercase unique versions of the mentions" do
        post = Fabricate.build(:post, post_args.merge(raw: "@Jake @Finn @Jake"))
        expect(post.raw_mentions).to eq(%w[jake finn])
      end

      it "ignores pre" do
        # we need to force an inline
        post = Fabricate.build(:post, post_args.merge(raw: "p <pre>@Jake</pre> @Finn"))
        expect(post.raw_mentions).to eq(["finn"])
      end

      it "catches content between pre tags" do
        # per common mark we need to force an inline
        post = Fabricate.build(:post, post_args.merge(raw: "a <pre>hello</pre> @Finn <pre></pre>"))
        expect(post.raw_mentions).to eq(["finn"])
      end

      it "ignores code" do
        post = Fabricate.build(:post, post_args.merge(raw: "@Jake `@Finn`"))
        expect(post.raw_mentions).to eq(["jake"])
      end

      it "ignores quotes" do
        post =
          Fabricate.build(
            :post,
            post_args.merge(raw: "[quote=\"Evil Trout\"]\n@Jake\n[/quote]\n@Finn"),
          )
        expect(post.raw_mentions).to eq(["finn"])
      end

      it "handles underscore in username" do
        post = Fabricate.build(:post, post_args.merge(raw: "@Jake @Finn @Jake_Old"))
        expect(post.raw_mentions).to eq(%w[jake finn jake_old])
      end

      it "handles hyphen in groupname" do
        post = Fabricate.build(:post, post_args.merge(raw: "@org-board"))
        expect(post.raw_mentions).to eq(["org-board"])
      end
    end

    context "with max mentions" do
      fab!(:newuser) { Fabricate(:user, trust_level: TrustLevel[0]) }
      let(:post_with_one_mention) { post_with_body("@Jake is the person I'm mentioning", newuser) }
      let(:post_with_two_mentions) do
        post_with_body("@Jake @Finn are the people I'm mentioning", newuser)
      end

      context "with new user" do
        before do
          SiteSetting.newuser_max_mentions_per_post = 1
          SiteSetting.max_mentions_per_post = 5
        end

        it "allows a new user to have newuser_max_mentions_per_post mentions" do
          expect(post_with_one_mention).to be_valid
        end

        it "doesn't allow a new user to have more than newuser_max_mentions_per_post mentions" do
          expect(post_with_two_mentions).not_to be_valid
        end
      end

      context "when not a new user" do
        before do
          SiteSetting.newuser_max_mentions_per_post = 0
          SiteSetting.max_mentions_per_post = 1
        end

        it "allows max_mentions_per_post mentions" do
          post_with_one_mention.user.trust_level = TrustLevel[1]
          expect(post_with_one_mention).to be_valid
        end

        it "doesn't allow to have more than max_mentions_per_post mentions" do
          post_with_two_mentions.user.trust_level = TrustLevel[1]
          expect(post_with_two_mentions).not_to be_valid
        end
      end
    end
  end

  describe "validation" do
    it "validates our default post" do
      expect(Fabricate.build(:post, post_args)).to be_valid
    end

    it "create blank posts as invalid" do
      expect(Fabricate.build(:post, raw: "")).not_to be_valid
    end
  end

  describe "whispers as first posts" do
    fab!(:topic)

    it "rejects a whisper in a topic without posts when validations are skipped" do
      whisper = Fabricate.build(:post, topic:, post_type: Post.types[:whisper])

      expect(whisper.save(validate: false)).to eq(false)
      expect(whisper.errors[:base]).to eq([I18n.t("move_posts.first_post_is_whisper")])
      expect(topic.posts.reload).to be_empty
    end

    it "rejects moving a whisper reply to the start of another topic when validations are skipped" do
      whisper = Fabricate(:whisper)
      whisper.assign_attributes(topic:, post_number: 1)

      expect(whisper.save(validate: false)).to eq(false)
      expect(topic.posts.reload).to be_empty
    end

    it "keeps an existing whispered first post editable" do
      post = Fabricate(:post, topic:)
      post.update_column(:post_type, Post.types[:whisper])

      expect(post.reload.update(raw: "an edited whispered opening post")).to eq(true)
    end
  end

  describe "raw_hash" do
    let(:raw) { "this is our test post body" }
    let(:post) { post_with_body(raw) }

    it "returns a value" do
      expect(post.raw_hash).to be_present
    end

    it "returns blank for a nil body" do
      post.raw = nil
      expect(post.raw_hash).to be_blank
    end

    it "returns the same value for the same raw" do
      expect(post.raw_hash).to eq(post_with_body(raw).raw_hash)
    end

    it "returns a different value for a different raw" do
      expect(post.raw_hash).not_to eq(post_with_body("something else").raw_hash)
    end

    it "returns a different value with different text case" do
      expect(post.raw_hash).not_to eq(post_with_body("THIS is OUR TEST post BODy").raw_hash)
    end
  end

  describe "revise" do
    let(:post) { Fabricate(:post, post_args) }
    let(:first_version_at) { post.last_version_at }

    it "has no revision" do
      expect(post.revisions.size).to eq(0)
      expect(first_version_at).to be_present
      expect(post.revise(post.user, raw: post.raw)).to eq(false)
    end

    context "with the same body" do
      it "doesn't change version" do
        expect {
          post.revise(post.user, raw: post.raw)
          post.reload
        }.not_to change(post, :version)
      end
    end

    context "with grace period editing & edit windows" do
      before { SiteSetting.editing_grace_period = 1.minute.to_i }

      it "updates the post's link counts" do
        revised_at = post.updated_at + 2.minutes
        new_revised_at = revised_at + 2.minutes

        # grace period edit
        post.revise(post.user, { raw: "updated body" }, revised_at: post.updated_at + 10.seconds)
        post.reload
        expect(post.version).to eq(1)
        expect(post.public_version).to eq(1)
        expect(post.revisions.size).to eq(0)
        expect(post.last_version_at.to_i).to eq(first_version_at.to_i)

        # revision much later
        post.revise(post.user, { raw: "another updated body" }, revised_at: revised_at)
        post.reload
        expect(post.version).to eq(2)
        expect(post.public_version).to eq(2)
        expect(post.revisions.size).to eq(1)
        expect(post.last_version_at.to_i).to eq(revised_at.to_i)

        # new edit window
        post.revise(
          post.user,
          { raw: "yet another updated body" },
          revised_at: revised_at + 10.seconds,
        )
        post.reload
        expect(post.version).to eq(2)
        expect(post.public_version).to eq(2)
        expect(post.revisions.size).to eq(1)
        expect(post.last_version_at.to_i).to eq(revised_at.to_i)

        # after second window
        post.revise(
          post.user,
          { raw: "yet another, another updated body" },
          revised_at: new_revised_at,
        )
        post.reload
        expect(post.version).to eq(3)
        expect(post.public_version).to eq(3)
        expect(post.revisions.size).to eq(2)
        expect(post.last_version_at.to_i).to eq(new_revised_at.to_i)
      end
    end

    context "with rate limiter" do
      let(:changed_by) { coding_horror }

      it "triggers a rate limiter" do
        EditRateLimiter.any_instance.expects(:performed!)
        post.revise(changed_by, raw: "updated body")
      end
    end

    context "with a new body" do
      let(:changed_by) { coding_horror }
      let!(:result) { post.revise(changed_by, raw: "updated body") }

      it "acts correctly" do
        expect(result).to eq(true)
        expect(post.raw).to eq("updated body")
        expect(post.invalidate_oneboxes).to eq(true)
        expect(post.version).to eq(2)
        expect(post.public_version).to eq(2)
        expect(post.revisions.size).to eq(1)
        expect(post.revisions.first.user).to be_present
      end

      context "when second poster posts again quickly" do
        it "is a grace period edit, because the second poster posted again quickly" do
          SiteSetting.editing_grace_period = 1.minute.to_i
          post.revise(
            changed_by,
            { raw: "yet another updated body" },
            revised_at: post.updated_at + 10.seconds,
          )
          post.reload

          expect(post.version).to eq(2)
          expect(post.public_version).to eq(2)
          expect(post.revisions.size).to eq(1)
        end
      end
    end
  end

  describe "before save" do
    let(:cooked) do
      "<p><div class=\"lightbox-wrapper\"><a data-download-href=\"//localhost:3000/#{upload_path}/34784374092783e2fef84b8bc96d9b54c11ceea0\" href=\"//localhost:3000/#{upload_path}/original/1X/34784374092783e2fef84b8bc96d9b54c11ceea0.gif\" class=\"lightbox\" title=\"Sword reworks.gif\"><img src=\"//localhost:3000/#{upload_path}/optimized/1X/34784374092783e2fef84b8bc96d9b54c11ceea0_1_690x276.gif\" width=\"690\" height=\"276\"><div class=\"meta\">\n<span class=\"filename\">Sword reworks.gif</span><span class=\"informations\">1000x400 1000 KB</span><span class=\"expand\"></span>\n</div></a></div></p>"
    end

    let(:post) do
      Fabricate(
        :post,
        raw:
          "<img src=\"/#{upload_path}/original/1X/34784374092783e2fef84b8bc96d9b54c11ceea0.gif\" width=\"690\" height=\"276\">",
        cooked: cooked,
      )
    end

    it "does not cook the post when raw is unchanged" do
      post.save!
      expect(post.cooked).to eq(cooked)
    end
  end

  describe "after save" do
    let(:post) { Fabricate(:post, post_args) }

    it "has correct info set" do
      expect(post.user_deleted?).to eq(false)
      expect(post.post_number).to be_present
      expect(post.excerpt).to be_present
      expect(post.post_type).to eq(Post.types[:regular])
      expect(post.revisions).to be_blank
      expect(post.cooked).to be_present
      expect(post.external_id).to be_present
      expect(post.quote_count).to eq(0)
      expect(post.replies).to be_blank
    end

    context "with extract_quoted_post_numbers" do
      let!(:post) { Fabricate(:post, post_args) }
      let(:reply) { Fabricate.build(:post, post_args) }

      it "finds the quote when in the same topic" do
        reply.raw =
          "[quote=\"EvilTrout, post:#{post.post_number}, topic:#{post.topic_id}\"]hello[/quote]"
        reply.extract_quoted_post_numbers
        expect(reply.quoted_post_numbers).to eq([post.post_number])
      end

      it "doesn't find the quote in a different topic" do
        reply.raw =
          "[quote=\"EvilTrout, post:#{post.post_number}, topic:#{post.topic_id + 1}\"]hello[/quote]"
        reply.extract_quoted_post_numbers
        expect(reply.quoted_post_numbers).to be_blank
      end

      it "doesn't find the quote in the same post" do
        reply = Fabricate.build(:post, post_args.merge(post_number: 646))
        reply.raw =
          "[quote=\"EvilTrout, post:#{reply.post_number}, topic:#{post.topic_id}\"]hello[/quote]"
        reply.extract_quoted_post_numbers
        expect(reply.quoted_post_numbers).to be_blank
      end
    end

    context "with a new reply" do
      fab!(:topic)
      let(:other_user) { coding_horror }
      let(:reply_text) { "[quote=\"Evil Trout, post:1\"]\nhello\n[/quote]\nHmmm!" }
      let!(:post) do
        PostCreator.new(topic.user, raw: Fabricate.build(:post).raw, topic_id: topic.id).create
      end
      let!(:reply) do
        PostCreator.new(
          other_user,
          raw: reply_text,
          topic_id: topic.id,
          reply_to_post_number: post.post_number,
        ).create
      end

      it "has a quote" do
        expect(reply.quote_count).to eq(1)
      end

      it "has a reply to the user of the original user" do
        expect(reply.reply_to_user).to eq(post.user)
      end

      it "increases the reply count of the parent" do
        post.reload
        expect(post.reply_count).to eq(1)
      end

      it "increases the reply count of the topic" do
        topic.reload
        expect(topic.reply_count).to eq(1)
      end

      it "is the child of the parent post" do
        expect(post.replies).to eq([reply])
      end

      it "doesn't change the post count when you edit the reply" do
        reply.raw = "updated raw"
        reply.save
        post.reload
        expect(post.reply_count).to eq(1)
      end

      context "with a multi-quote reply" do
        let!(:multi_reply) do
          raw =
            "[quote=\"Evil Trout, post:1\"]post1 quote[/quote]\nAha!\n[quote=\"Evil Trout, post:2\"]post2 quote[/quote]\nNeat-o"
          PostCreator.new(
            other_user,
            raw: raw,
            topic_id: topic.id,
            reply_to_post_number: post.post_number,
          ).create
        end

        it "has the correct info set" do
          expect(multi_reply.quote_count).to eq(2)
          expect(post.replies.include?(multi_reply)).to eq(true)
          expect(reply.replies.include?(multi_reply)).to eq(true)
        end
      end
    end
  end

  describe "summary" do
    let!(:p1) { Fabricate(:post, post_args.merge(score: 4, percent_rank: 0.33)) }
    let!(:p2) { Fabricate(:post, post_args.merge(score: 10, percent_rank: 0.66)) }
    let!(:p3) { Fabricate(:post, post_args.merge(score: 5, percent_rank: 0.99)) }

    fab!(:p4) { Fabricate(:post, percent_rank: 0.99) }

    it "returns the OP and posts above the threshold in summary mode" do
      SiteSetting.summary_percent_filter = 66
      expect(Post.summary(topic.id).order(:post_number)).to eq([p1, p2])
      expect(Post.summary(p4.topic.id)).to eq([p4])
    end
  end

  describe "sort_order" do
    context "with a regular topic" do
      let!(:p1) { Fabricate(:post, post_args) }
      let!(:p2) { Fabricate(:post, post_args) }
      let!(:p3) { Fabricate(:post, post_args) }

      it "defaults to created order" do
        expect(Post.regular_order).to eq([p1, p2, p3])
      end
    end
  end

  describe "reply_ids" do
    fab!(:topic)
    let!(:p1) { Fabricate(:post, topic: topic, post_number: 1) }
    let!(:p2) { Fabricate(:post, topic: topic, post_number: 2, reply_to_post_number: 1) }
    let!(:p3) { Fabricate(:post, topic: topic, post_number: 3) }
    let!(:p4) { Fabricate(:post, topic: topic, post_number: 4, reply_to_post_number: 2) }
    let!(:p5) { Fabricate(:post, topic: topic, post_number: 5, reply_to_post_number: 4) }
    let!(:p6) { Fabricate(:post, topic: topic, post_number: 6) }

    before do
      PostReply.create!(post: p1, reply: p2)
      PostReply.create!(post: p2, reply: p4)
      PostReply.create!(post: p2, reply: p6) # simulates p6 quoting p2
      PostReply.create!(post: p3, reply: p5) # simulates p5 quoting p3
      PostReply.create!(post: p4, reply: p5)
      PostReply.create!(post: p6, reply: p6) # https://meta.discourse.org/t/topic-quoting-itself-displays-reply-indicator/76085
    end

    it "returns the reply ids and their level" do
      expect(p1.reply_ids).to eq(
        [{ id: p2.id, level: 1 }, { id: p4.id, level: 2 }, { id: p6.id, level: 2 }],
      )
      expect(p2.reply_ids).to eq([{ id: p4.id, level: 1 }, { id: p6.id, level: 1 }])
      expect(p3.reply_ids).to be_empty # has no replies
      expect(p4.reply_ids).to be_empty # p5 replies to 2 posts (p4 and p3)
      expect(p5.reply_ids).to be_empty # has no replies
      expect(p6.reply_ids).to be_empty # quotes itself
    end

    it "ignores posts moved to other topics" do
      p2.update_column(:topic_id, Fabricate(:topic).id)
      expect(p1.reply_ids).to be_blank
    end

    it "doesn't include the same reply twice" do
      PostReply.create!(post: p4, reply: p1)
      expect(p1.reply_ids.size).to eq(4)
    end

    it "returns the lowest level when a post is reachable at multiple depths" do
      PostReply.create!(post: p1, reply: p4)

      expect(p1.reply_ids(only_replies_to_single_post: false)).to include(
        { id: p4.id, level: 1 },
        { id: p5.id, level: 2 },
      )
    end

    it "preserves minimum depth for cycles back to the starting post" do
      PostReply.create!(post: p4, reply: p1)

      expect(p1.reply_ids(only_replies_to_single_post: false)).to include({ id: p1.id, level: 3 })
    end

    it "counts incoming replies from unreachable parent posts when filtering single-post replies" do
      other_post = Fabricate(:post, topic: topic)
      PostReply.create!(post: other_post, reply: p2)

      expect(p1.reply_ids).not_to include(a_hash_including(id: p2.id))
      expect(p1.reply_ids(only_replies_to_single_post: false)).to include({ id: p2.id, level: 1 })
    end

    it "does not return replies past MAX_REPLY_LEVEL" do
      chain_topic = Fabricate(:topic)
      chain = (1..4).map { |post_number| Fabricate(:post, topic: chain_topic, post_number:) }
      chain.each_cons(2) { |quoted, reply| PostReply.create!(post: quoted, reply:) }

      result = stub_const(Post, :MAX_REPLY_LEVEL, 2) { chain.first.reply_ids }

      expect(result).to eq([{ id: chain[1].id, level: 1 }, { id: chain[2].id, level: 2 }])
    end

    it "caps reachable replies at MAX_REPLY_IDS" do
      chain_topic = Fabricate(:topic)
      chain = (1..5).map { |post_number| Fabricate(:post, topic: chain_topic, post_number:) }
      chain.each_cons(2) { |quoted, reply| PostReply.create!(post: quoted, reply:) }

      result = stub_const(Post, :MAX_REPLY_IDS, 2) { chain.first.reply_ids }

      expect(result).to eq([{ id: chain[1].id, level: 1 }, { id: chain[2].id, level: 2 }])
    end

    it "caps traversed reply edges at MAX_REPLY_EDGES" do
      fan_topic = Fabricate(:topic)
      root = Fabricate(:post, topic: fan_topic, post_number: 1)
      replies = (2..4).map { |post_number| Fabricate(:post, topic: fan_topic, post_number:) }
      replies.each { |reply| PostReply.create!(post: root, reply:) }

      result =
        stub_const(Post, :MAX_REPLY_EDGES, 2) { root.reply_ids(only_replies_to_single_post: false) }

      expect(result.size).to eq(2)
    end

    it "does not skip any replies" do
      expect(p1.reply_ids(only_replies_to_single_post: false)).to eq(
        [
          { id: p2.id, level: 1 },
          { id: p4.id, level: 2 },
          { id: p5.id, level: 3 },
          { id: p6.id, level: 2 },
        ],
      )
      expect(p2.reply_ids(only_replies_to_single_post: false)).to eq(
        [{ id: p4.id, level: 1 }, { id: p5.id, level: 2 }, { id: p6.id, level: 1 }],
      )
      expect(p3.reply_ids(only_replies_to_single_post: false)).to eq([{ id: p5.id, level: 1 }])
      expect(p4.reply_ids(only_replies_to_single_post: false)).to eq([{ id: p5.id, level: 1 }])
      expect(p5.reply_ids(only_replies_to_single_post: false)).to be_empty # has no replies
      expect(p6.reply_ids(only_replies_to_single_post: false)).to be_empty # quotes itself
    end
  end

  describe "urls" do
    it "no-ops for empty list" do
      expect(Post.urls([])).to eq({})
    end

    # integration test -> should move to centralized integration test
    it "finds urls for posts presented" do
      p1 = Fabricate(:post)
      p2 = Fabricate(:post)
      expect(Post.urls([p1.id, p2.id])).to eq(p1.id => p1.url, p2.id => p2.url)
    end
  end

  describe "details" do
    it "adds details" do
      post = Fabricate.build(:post)
      post.add_detail("key", "value")
      expect(post.post_details.size).to eq(1)
      expect(post.post_details.first.key).to eq("key")
      expect(post.post_details.first.value).to eq("value")
    end

    it "can find a post by a detail" do
      detail = Fabricate(:post_detail)
      post = detail.post
      expect(Post.find_by_detail(detail.key, detail.value).id).to eq(post.id)
    end
  end

  describe "cooking" do
    let(:post) do
      Fabricate.build(
        :post,
        post_args.merge(
          raw: "please read my blog http://blog.example.com",
          user: Fabricate(:user, refresh_auto_groups: true),
        ),
      )
    end

    it "always follows links for staff" do
      SiteSetting.tl3_links_no_follow = true
      post.user.trust_level = 1
      post.user.moderator = true
      post.save

      expect(post.cooked).not_to match(/nofollow/)
    end

    it "adds nofollow to links for trust levels below 3" do
      post.user.trust_level = 2
      post.save
      expect(post.cooked).to match(/noopener nofollow ugc/)
    end

    it "when tl3_links_no_follow is false, should not add nofollow for trust level 3 and higher" do
      SiteSetting.tl3_links_no_follow = false
      post.user.trust_level = 3
      post.save
      expect(post.cooked).not_to match(/nofollow/)
    end

    it "when tl3_links_no_follow is true, should add nofollow for trust level 3 and higher" do
      SiteSetting.tl3_links_no_follow = true
      post.user.trust_level = 3
      post.save
      expect(post.cooked).to match(/noopener nofollow ugc/)
    end

    it "passes the last_editor_id as the markdown user_id option and post_id" do
      post.save
      post.reload
      PostAnalyzer
        .any_instance
        .expects(:cook)
        .with(
          post.raw,
          {
            cook_method: Post.cook_methods[:regular],
            user_id: post.last_editor_id,
            hashtag_user_ids: [post.user_id, post.last_editor_id],
            topic_id: post.topic_id,
            post_id: post.id,
          },
        )
      post.cook(post.raw)
      user_editor = Fabricate(:user)
      post.update!(last_editor_id: user_editor.id)
      PostAnalyzer
        .any_instance
        .expects(:cook)
        .with(
          post.raw,
          {
            cook_method: Post.cook_methods[:regular],
            user_id: user_editor.id,
            hashtag_user_ids: [post.user_id, user_editor.id],
            topic_id: post.topic_id,
            post_id: post.id,
          },
        )
      post.cook(post.raw)
    end

    it "uses an explicit rendering user without changing edit attribution" do
      post.save
      post.reload

      rendering_user = Fabricate(:user)
      original_last_editor_id = post.last_editor_id
      post.rendering_user_id = rendering_user.id

      PostAnalyzer
        .any_instance
        .expects(:cook)
        .with(
          post.raw,
          {
            cook_method: Post.cook_methods[:regular],
            user_id: rendering_user.id,
            hashtag_user_ids: [post.user_id, post.last_editor_id, rendering_user.id],
            topic_id: post.topic_id,
            post_id: post.id,
          },
        )

      post.cook(post.raw)

      expect(post.last_editor_id).to eq(original_last_editor_id)
    end

    it "does not resolve a hashtag hidden from the explicit rendering user" do
      category = Fabricate(:private_category, group: Fabricate(:group), slug: "rendering-secret")
      author = Fabricate(:admin)
      rendering_user = Fabricate(:user)
      rendered_post = Fabricate(:post, user: author, last_editor_id: author.id)

      rendered_post.rendering_user_id = rendering_user.id

      expect(rendered_post.cook("#rendering-secret")).not_to include(category.name)
    end

    it "retains an explicit rendering user across reloads and rebakes" do
      category = Fabricate(:private_category, group: Fabricate(:group), slug: "rebake-secret")
      author = Fabricate(:admin)
      rendering_user = Fabricate(:user)
      rendered_post =
        Fabricate(:post, user: author, last_editor_id: author.id, raw: "#rebake-secret")

      rendered_post.rendering_user_id = rendering_user.id
      rendered_post.save!

      reloaded_post = Post.find(rendered_post.id)
      reloaded_post.rebake!

      expect(reloaded_post.reload.cooked).not_to include(category.name)
      expect(reloaded_post.rendering_user_id).to eq(rendering_user.id)
    end

    it "does not resolve a hashtag that one of the post's writers cannot see" do
      category = Fabricate(:private_category, group: Fabricate(:group), slug: "secret-plans")
      admin = Fabricate(:admin)
      authored_post = Fabricate(:post, user:, last_editor_id: admin.id)
      revised_post = Fabricate(:post, user: admin, last_editor_id: admin.id)
      Fabricate(:post_revision, post: revised_post, user:)

      expect(authored_post.cook("#secret-plans")).not_to include(category.name)
      expect(revised_post.cook("#secret-plans")).not_to include(category.name)
    end

    context "when the post is a system message" do
      subject(:cooked) { system_message.cook("##{restricted_category.slug}") }

      fab!(:recipient, :user)
      fab!(:restricted_category) { Fabricate(:private_category, group: Fabricate(:group)) }

      let(:system_message) { SystemMessage.create(recipient, :welcome_user) }

      context "when the recipient cannot see the category" do
        it "does not resolve the hashtag" do
          expect(cooked).not_to include(restricted_category.name)
        end
      end

      context "when the recipient can see the category" do
        before { restricted_category.groups.first.add(recipient) }

        it "resolves the hashtag" do
          expect(cooked).to include(restricted_category.name)
        end
      end
    end

    describe "mentions" do
      fab!(:group) do
        Fabricate(
          :group,
          visibility_level: Group.visibility_levels[:members],
          mentionable_level: Group::ALIAS_LEVELS[:members_mods_and_admins],
        )
      end

      before { Jobs.run_immediately! }

      describe "when user can not mention a group" do
        it "does not add the notify class to the mention" do
          post = Fabricate(:post, raw: "hello @#{group.name}")
          post.trigger_post_process
          post.reload

          expect(post.cooked).to eq(
            %Q|<p>hello <a class="mention-group" href="/groups/#{group.name}">@#{group.name}</a></p>|,
          )
        end
      end

      describe "when user can mention a group" do
        before { group.add(post.user) }

        it "creates the mention" do
          post.update!(raw: "hello @#{group.name}")
          post.trigger_post_process
          post.reload

          expect(post.cooked).to eq(
            %Q|<p>hello <a class="mention-group notify" href="/groups/#{group.name}">@#{group.name}</a></p>|,
          )
        end
      end

      describe "when group owner can mention a group" do
        before do
          group.update!(mentionable_level: Group::ALIAS_LEVELS[:owners_mods_and_admins])
          group.add_owner(post.user)
        end

        it "creates the mention" do
          post.update!(raw: "hello @#{group.name}")
          post.trigger_post_process
          post.reload

          expect(post.cooked).to eq(
            %Q|<p>hello <a class="mention-group notify" href="/groups/#{group.name}">@#{group.name}</a></p>|,
          )
        end
      end
    end
  end

  describe "has_host_spam" do
    let(:raw) do
      "hello from my site http://www.example.net http://#{GlobalSetting.hostname} http://#{RailsMultisite::ConnectionManagement.current_hostname}"
    end

    it "correctly detects host spam" do
      post = Fabricate(:post, raw: raw)

      expect(post.total_hosts_usage).to eq("www.example.net" => 1)
      post.acting_user.trust_level = 0

      expect(post.has_host_spam?).to eq(false)

      SiteSetting.newuser_spam_host_threshold = 1

      expect(post.has_host_spam?).to eq(true)

      SiteSetting.allowed_spam_host_domains = "bla.com|boo.com | example.net "
      expect(post.has_host_spam?).to eq(false)
    end

    it "doesn't punish staged users" do
      SiteSetting.newuser_spam_host_threshold = 1
      user = Fabricate(:user, staged: true, trust_level: 0)
      post = Fabricate(:post, raw: raw, user: user)
      expect(post.has_host_spam?).to eq(false)
    end

    it "punishes previously staged users that were created within 1 day" do
      SiteSetting.newuser_spam_host_threshold = 1
      SiteSetting.newuser_max_links = 3
      user = Fabricate(:user, staged: true, trust_level: 0)
      user.created_at = 1.hour.ago
      user.unstage!
      post = Fabricate(:post, raw: raw, user: user)
      expect(post.has_host_spam?).to eq(true)
    end

    it "doesn't punish previously staged users over 1 day old" do
      SiteSetting.newuser_spam_host_threshold = 1
      SiteSetting.newuser_max_links = 3
      user = Fabricate(:user, staged: true, trust_level: 0)
      user.created_at = 2.days.ago
      user.unstage!
      post = Fabricate(:post, raw: raw, user: user)
      expect(post.has_host_spam?).to eq(false)
    end

    it "ignores private messages" do
      SiteSetting.newuser_spam_host_threshold = 1
      user = Fabricate(:user, trust_level: 0)
      post =
        Fabricate(:post, raw: raw, user: user, topic: Fabricate(:private_message_topic, user: user))
      expect(post.has_host_spam?).to eq(false)
    end

    it "does not allowlist domains that merely end with an allowed domain" do
      SiteSetting.newuser_spam_host_threshold = 1
      SiteSetting.allowed_spam_host_domains = "example.com"
      user = Fabricate(:user, trust_level: 0)
      post = Fabricate(:post, raw: "check out http://attacker-example.com/page", user: user)
      post.acting_user.trust_level = 0
      expect(post.has_host_spam?).to eq(true)
    end
  end

  it "has custom fields" do
    post = Fabricate(:post)
    expect(post.custom_fields["a"]).to eq(nil)

    post.custom_fields["Tommy"] = "Hanks"
    post.custom_fields["Vincent"] = "Vega"
    post.save

    post = Post.find(post.id)
    expect(post.custom_fields).to eq("Tommy" => "Hanks", "Vincent" => "Vega")
  end

  describe "#system_message?" do
    fab!(:recipient, :user)

    let(:system_message) { SystemMessage.create(recipient, :welcome_user) }

    context "when the post is the first post of a system message topic" do
      subject(:post) { system_message }

      it { is_expected.to be_a_system_message }
    end

    context "when the post is a reply in a system message topic" do
      subject(:reply) { Fabricate(:post, topic: system_message.topic, user: recipient) }

      it { is_expected.not_to be_a_system_message }
    end

    context "when the post is the first post of a regular topic" do
      subject(:post) { Fabricate(:post) }

      it { is_expected.not_to be_a_system_message }
    end
  end

  describe "#excerpt_for_topic" do
    it "returns a topic excerpt, defaulting to 220 chars" do
      expected_excerpt =
        "This is a sample post with semi-long raw content. The raw content is also more than \ntwo hundred characters to satisfy any test conditions that require content longer \nthan the typical test post raw content. It really is&hellip;"
      post = Fabricate(:post_with_long_raw_content)
      post.rebake!
      excerpt = post.excerpt_for_topic
      expect(excerpt).to eq(expected_excerpt)
    end

    it "respects the site setting for topic excerpt" do
      SiteSetting.topic_excerpt_maxlength = 10
      expected_excerpt = "This is a &hellip;"
      post = Fabricate(:post_with_long_raw_content)
      post.rebake!
      excerpt = post.excerpt_for_topic
      expect(excerpt).to eq(expected_excerpt)
    end
  end
end
