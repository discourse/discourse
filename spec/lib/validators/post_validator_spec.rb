# frozen_string_literal: true

RSpec.describe PostValidator do
  fab!(:topic)
  let(:post) { build(:post, topic: topic) }
  let(:validator) { PostValidator.new({}) }

  describe "post_body_validator" do
    it "rejects a post with an empty body" do
      post.raw = ""
      validator.post_body_validator(post)
      expect(post.errors).to_not be_empty
    end

    context "when empty raw can bypass validation" do
      let(:validator) { PostValidator.new(skip_post_body: true) }

      it "accepts an empty body when enabled in site settings" do
        post.raw = ""
        validator.post_body_validator(post)
        expect(post.errors).to be_empty
      end
    end

    context "when post's topic is a PM between a human and a non human user" do
      fab!(:robot, :bot)
      fab!(:user)

      let(:topic) do
        Fabricate(
          :private_message_topic,
          topic_allowed_users: [
            Fabricate.build(:topic_allowed_user, user: robot),
            Fabricate.build(:topic_allowed_user, user: user),
          ],
        )
      end

      it "accepts a post with an empty body" do
        post = Fabricate.build(:post, topic: topic)
        post.raw = ""
        validator.post_body_validator(post)

        expect(post.errors).to be_empty
      end

      it "respects the max body length" do
        SiteSetting.max_post_length = 5
        post = Fabricate.build(:post, topic: topic)
        post.raw = "that's too much mate"
        validator.post_body_validator(post)

        expect(post.errors.count).to eq(1)
        expect(post.errors[:raw]).to contain_exactly(
          I18n.t("errors.messages.too_long_validation", count: 5, length: 20),
        )
      end
    end

    context "when post is a whisper" do
      fab!(:moderator)

      before do
        SiteSetting.min_post_length = 20
        SiteSetting.body_min_entropy = 7
      end

      it "allows short and low-entropy bodies from non-admins" do
        %w[k ok 👍].each do |raw|
          whisper =
            Fabricate.build(:post, topic:, user: moderator, post_type: Post.types[:whisper], raw:)
          validator.post_body_validator(whisper)
          expect(whisper.errors).to be_empty
        end
      end

      it "rejects a blank body" do
        whisper =
          Fabricate.build(
            :post,
            topic:,
            user: moderator,
            post_type: Post.types[:whisper],
            raw: "   ",
          )
        validator.post_body_validator(whisper)
        expect(whisper.errors[:raw]).to contain_exactly(I18n.t("errors.messages.blank"))
      end

      it "enforces max body length and watched words" do
        SiteSetting.max_post_length = 5
        whisper =
          Fabricate.build(
            :post,
            topic:,
            user: moderator,
            post_type: Post.types[:whisper],
            raw: "too long",
          )
        validator.post_body_validator(whisper)
        expect(whisper.errors[:raw]).to contain_exactly(
          I18n.t("errors.messages.too_long_validation", count: 5, length: 8),
        )

        SiteSetting.max_post_length = 100
        Fabricate(:watched_word, word: "badword", action: WatchedWord.actions[:block])
        blocked_whisper =
          Fabricate.build(
            :post,
            topic:,
            user: moderator,
            post_type: Post.types[:whisper],
            raw: "badword",
          )
        validator.post_body_validator(blocked_whisper)
        expect(blocked_whisper.errors[:base]).to be_present
      end

      it "still enforces minimum length on non-whisper posts from non-admins" do
        regular_post = Fabricate.build(:post, topic:, user: moderator, raw: "ok")
        validator.post_body_validator(regular_post)
        expect(regular_post.errors[:raw]).to be_present
      end
    end

    context "when acting user is an admin" do
      fab!(:admin)

      before do
        SiteSetting.min_post_length = 20
        SiteSetting.min_first_post_length = 20
        SiteSetting.min_personal_message_post_length = 10
        SiteSetting.body_min_entropy = 7
      end

      it "allows short and low-entropy bodies on replies, first posts, and private messages" do
        reply = Fabricate.build(:post, topic:, user: admin, raw: "👍")
        validator.post_body_validator(reply)
        expect(reply.errors).to be_empty

        first_post = Fabricate.build(:post, topic:, user: admin, post_number: 1, raw: "k")
        validator.post_body_validator(first_post)
        expect(first_post.errors).to be_empty

        pm_topic = Fabricate(:private_message_topic)
        pm_post = Fabricate.build(:post, topic: pm_topic, user: admin, raw: "ok")
        validator.post_body_validator(pm_post)
        expect(pm_post.errors).to be_empty
      end

      it "allows an admin editing another user's post to a short body" do
        post.acting_user = admin
        post.raw = "ok"
        validator.post_body_validator(post)
        expect(post.errors).to be_empty
      end

      it "rejects a blank body on regular posts" do
        admin_post = Fabricate.build(:post, topic:, user: admin, raw: "")
        validator.post_body_validator(admin_post)
        expect(admin_post.errors[:raw]).to contain_exactly(I18n.t("errors.messages.blank"))
      end

      it "still allows a blank body on a first post with a featured link" do
        featured_topic = Fabricate(:topic, featured_link: "https://example.com")
        first_post =
          Fabricate.build(:post, topic: featured_topic, user: admin, post_number: 1, raw: "")
        validator.post_body_validator(first_post)
        expect(first_post.errors).to be_empty
      end

      it "respects the max body length" do
        SiteSetting.max_post_length = 5
        admin_post = Fabricate.build(:post, topic:, user: admin, raw: "that's too much mate")
        validator.post_body_validator(admin_post)

        expect(admin_post.errors[:raw]).to contain_exactly(
          I18n.t("errors.messages.too_long_validation", count: 5, length: 20),
        )
      end
    end
  end

  describe "watched_words_approval_edit_validator" do
    fab!(:user)
    fab!(:watched_word) do
      Fabricate(:watched_word, word: "approve", action: WatchedWord.actions[:require_approval])
    end

    def edit(raw, to:, by: user, topic: self.topic)
      post = Fabricate(:post, topic:, user:, raw:)
      post.raw = to
      post.acting_user = by
      validator.watched_words_approval_edit_validator(post)
      post.errors
    end

    it "rejects edits adding watched words that need approval" do
      expect(edit("hello world", to: "hello world approve")).to be_present
    end

    it "accepts edits keeping the existing watched words" do
      expect(edit("hello approve", to: "hello world, Approve")).to be_empty
    end

    it "rejects edits repeating existing watched words" do
      expect(edit("hello approve", to: "hello approve approve")).to be_present
    end

    it "rejects edits adding zero-width watched regexps" do
      SiteSetting.watched_words_regular_expressions = true
      Fabricate(:watched_word, word: "(?=blocked)", action: WatchedWord.actions[:require_approval])

      expect(edit("hello world", to: "hello blocked")).to be_present
      expect(edit("hello approve", to: "hello approve blocked")).to be_present
    end

    it "accepts new posts, and edits from staff, bots, and in personal messages" do
      raw = "hello world"
      edited = "hello world approve"
      new_post = Fabricate.build(:post, topic:, user:, raw: edited)
      validator.watched_words_approval_edit_validator(new_post)

      expect(new_post.errors).to be_empty
      expect(edit(raw, to: edited, by: Fabricate(:moderator))).to be_empty
      expect(edit(raw, to: edited, by: Fabricate(:bot))).to be_empty
      expect(edit(raw, to: edited, topic: Fabricate(:private_message_topic))).to be_empty
    end
  end

  describe "#stripped_length" do
    it "adds an error for short raw" do
      post.raw = "abc"
      validator.stripped_length(post)
      expect(post.errors.count).to eq(1)
    end

    it "counts emoji as a single character" do
      post.raw = ":smiling_face_with_three_hearts:" * (SiteSetting.min_post_length - 1)
      validator.stripped_length(post)
      expect(post.errors.count).to eq(1)

      post = build(:post, topic: topic)
      post.raw = ":smiling_face_with_three_hearts:" * SiteSetting.min_post_length
      validator.stripped_length(post)
      expect(post.errors.count).to eq(0)
    end

    it "counts multiple characters as a single character" do
      post.raw = "." * SiteSetting.min_post_length
      validator.stripped_length(post)
      expect(post.errors.count).to eq(1)

      post = build(:post, topic: topic)
      post.raw = "," * SiteSetting.min_post_length
      validator.stripped_length(post)
      expect(post.errors.count).to eq(1)

      post = build(:post, topic: topic)
      post.raw = "<!-- #{"very long comment" * SiteSetting.min_post_length} -->"
      validator.stripped_length(post)
      expect(post.errors.count).to eq(1)
    end

    it "allows only explicitly declared system-generated length overhead" do
      SiteSetting.max_post_length = 20

      post.system_generated_post_length_overhead_actor = Discourse.system_user
      post.raw = "x" * 25
      post.system_generated_post_length_overhead = 5
      validator.stripped_length(post)

      expect(post.errors).to be_empty

      post.errors.clear
      post.raw = "x" * 26
      validator.stripped_length(post)

      expect(post.errors[:raw]).to be_present

      post.errors.clear
      post.system_generated_post_length_overhead_actor = post.user
      post.raw = "x" * 25
      validator.stripped_length(post)

      expect(post.errors[:raw]).to be_present
    end

    it "adds no error for long raw" do
      post.raw = "this is a long topic body testing 123"
      validator.stripped_length(post)
      expect(post.errors.count).to eq(0)
    end

    it "ignores an html comment" do
      post.raw = "<!-- an html comment -->abc"
      validator.stripped_length(post)
      expect(post.errors.count).to eq(1)
    end

    it "ignores multiple html comments" do
      post.raw = "<!-- an html comment -->\n abc \n<!-- a comment -->"
      validator.stripped_length(post)
      expect(post.errors.count).to eq(1)
    end

    it "ignores nested html comments" do
      post.raw = "<!-- <!-- an html comment --> -->"
      validator.stripped_length(post)
      expect(post.errors.count).to eq(1)
    end

    context "when configured to count uploads" do
      before { SiteSetting.prevent_uploads_only_posts = false }

      it "counts image tags" do
        post.raw = "![A cute cat|690x472](upload://3NvZqZ2iBHjDjwNVI4QyZpkaC5r.png)"
        validator.stripped_length(post)
        expect(post.errors.count).to eq(0)
      end
    end

    context "when configured to not count uploads" do
      before { SiteSetting.prevent_uploads_only_posts = true }

      it "doesn't count image tags" do
        post.raw = "![A cute cat|690x472](upload://3NvZqZ2iBHjDjwNVI4QyZpkaC5r.png)"
        validator.stripped_length(post)
        expect(post.errors.count).to eq(1)
      end
    end
  end

  describe "max_posts_validator" do
    it "rejects new posts when the user exceeds the posting limit" do
      post.user.expects(:posted_too_much_in_topic?).returns(true)
      validator.max_posts_validator(post)
      expect(post.errors.count).to be > 0
    end

    it "allows edits when the user exceeds the posting limit" do
      post.user.stubs(:posted_too_much_in_topic?).returns(true)
      post.expects(:new_record?).returns(false)
      validator.max_posts_validator(post)
      expect(post.errors.count).to be(0)
    end

    it "accepts posts within the user's posting limit" do
      post.user.expects(:posted_too_much_in_topic?).returns(false)
      validator.max_posts_validator(post)
      expect(post.errors.count).to be(0)
    end
  end

  describe "unique_post_validator" do
    fab!(:user)
    fab!(:post) { Fabricate(:post, raw: "Non PM topic body", user: user, topic: topic) }
    fab!(:pm_post) do
      Fabricate(:post, raw: "PM topic body", user: user, topic: Fabricate(:private_message_topic))
    end

    before do
      SiteSetting.unique_posts_mins = 5

      post.store_unique_post_key
      pm_post.store_unique_post_key

      @key = post.unique_post_key
      @pm_key = pm_post.unique_post_key
    end

    after do
      Discourse.redis.del(@key)
      Discourse.redis.del(@pm_key)
    end

    context "when post is unique" do
      let(:new_post) { Fabricate.build(:post, user: user, raw: "unique content", topic: topic) }

      it "does not add a validation error" do
        validator.unique_post_validator(new_post)
        expect(new_post.errors.count).to eq(0)
      end

      it "does not add an error when changing an existing post" do
        post.raw = "changing raw"

        validator.unique_post_validator(post)
        expect(post.errors.count).to eq(0)
      end
    end

    context "when post is not unique" do
      def build_post(is_pm:, raw:)
        Fabricate.build(
          :post,
          user: user,
          raw: raw,
          topic: is_pm ? Fabricate.build(:private_message_topic) : topic,
        )
      end

      it "adds an error for duplicate posts" do
        new_post = build_post(is_pm: false, raw: post.raw)

        validator.unique_post_validator(new_post)
        expect(new_post.errors.to_hash.keys).to contain_exactly(:raw)
      end

      it "adds an error for duplicate PMs" do
        new_post = build_post(is_pm: true, raw: pm_post.raw)

        validator.unique_post_validator(new_post)
        expect(new_post.errors.to_hash.keys).to contain_exactly(:raw)
      end

      it "allows duplicate content across PMs and topics" do
        new_post = build_post(is_pm: true, raw: post.raw)

        validator.unique_post_validator(new_post)
        expect(new_post.errors.count).to eq(0)

        new_post = build_post(is_pm: false, raw: pm_post.raw)

        validator.unique_post_validator(new_post)
        expect(new_post.errors.count).to eq(0)
      end

      it "skips duplicate validation when post.skip_unique_check is true" do
        new_post = build_post(is_pm: false, raw: post.raw)

        new_post.skip_unique_check = true
        validator.unique_post_validator(new_post)
        expect(new_post.errors.count).to eq(0)
      end
    end
  end

  describe "max_mention_validator" do
    before do
      SiteSetting.newuser_max_mentions_per_post = 2
      SiteSetting.max_mentions_per_post = 3
    end

    it "rejects new users exceeding the mention limit" do
      post.acting_user = build(:newuser)
      post.expects(:raw_mentions).returns(%w[jake finn jake_old])
      validator.max_mention_validator(post)
      expect(post.errors.count).to be > 0
    end

    it "rejects leader users exceeding the mention limit" do
      post.acting_user = build(:trust_level_4)
      post.expects(:raw_mentions).returns(%w[jake finn jake_old jake_new])
      validator.max_mention_validator(post)
      expect(post.errors.count).to be > 0
    end

    it "accepts new users within the mention limit" do
      post.acting_user = build(:newuser)
      post.expects(:raw_mentions).returns(%w[jake finn])
      validator.max_mention_validator(post)
      expect(post.errors.count).to be(0)
    end

    it "accepts new users exceeding the mention limit in a PM" do
      post.acting_user = build(:newuser)
      post.topic.expects(:private_message?).returns(true)
      post.expects(:raw_mentions).returns(%w[jake finn jake_old])
      validator.max_mention_validator(post)
      expect(post.errors.count).to be(0)
    end

    it "accepts leader users within the mention limit" do
      post.acting_user = build(:trust_level_4)
      post.expects(:raw_mentions).returns(%w[jake finn jake_old])
      validator.max_mention_validator(post)
      expect(post.errors.count).to be(0)
    end

    it "exempts moderators from the mention limit" do
      post.acting_user = build(:moderator)
      post.expects(:raw_mentions).never
      validator.max_mention_validator(post)
      expect(post.errors.count).to be(0)
    end

    it "exempts admins from the mention limit" do
      post.acting_user = build(:admin)
      post.expects(:raw_mentions).never
      validator.max_mention_validator(post)
      expect(post.errors.count).to be(0)
    end
  end

  describe "max_quotes_validator" do
    before { SiteSetting.max_quotes_per_post = 3 }

    it "is invalid when the post has more quote openers than the limit" do
      post.raw = ([%([quote="user, post:1, topic:1"]), "[/quote]"] * 4).join("\n")
      validator.max_quotes_validator(post)
      expect(post.errors[:base]).to be_present
    end

    it "is valid when the post has quote openers at or below the limit" do
      post.raw = ([%([quote="user, post:1, topic:1"]), "[/quote]"] * 3).join("\n")
      validator.max_quotes_validator(post)
      expect(post.errors[:base]).to be_blank
    end

    it "counts unbalanced openers, not balanced quote pairs" do
      post.raw = %([quote="a, post:1, topic:1"]\n) * 4
      validator.max_quotes_validator(post)
      expect(post.errors[:base]).to be_present
    end

    it "counts plain [quote] openers too" do
      post.raw = "[quote]\n" * 4
      validator.max_quotes_validator(post)
      expect(post.errors[:base]).to be_present
    end

    it "counts quote openers with whitespace after the tag name" do
      post.raw = <<~RAW
        [quote]First quote[/quote]
        [quote ]Second quote[/quote]
        [quote\tsource=user]Third quote[/quote]
        [quote\u00A0]Fourth quote[/quote]
      RAW

      validator.max_quotes_validator(post)
      expect(post.errors[:base]).to contain_exactly(I18n.t(:too_many_quotes, count: 3))
    end

    it "is case-insensitive" do
      post.raw = "[QUOTE=foo]\n" * 4
      validator.max_quotes_validator(post)
      expect(post.errors[:base]).to be_present
    end

    it "is disabled when max_quotes_per_post is 0" do
      SiteSetting.max_quotes_per_post = 0
      post.raw = %([quote="a, post:1, topic:1"]\n) * 50
      validator.max_quotes_validator(post)
      expect(post.errors[:base]).to be_blank
    end
  end

  describe "max_embedded_media_validator" do
    fab!(:new_user) { Fabricate(:newuser, refresh_auto_groups: true) }

    before do
      SiteSetting.embedded_media_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      SiteSetting.newuser_max_embedded_media = 2
    end

    it "rejects new users exceeding the mention limit" do
      post.acting_user = new_user
      post.expects(:embedded_media_count).returns(3)
      validator.max_embedded_media_validator(post)
      expect(post.errors.count).to be > 0
    end

    it "accepts new users within the mention limit" do
      post.acting_user = new_user
      post.expects(:embedded_media_count).returns(2)
      validator.max_embedded_media_validator(post)
      expect(post.errors.count).to be(0)
    end

    it "rejects users with insufficient trust level" do
      SiteSetting.embedded_media_post_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
      post.acting_user = Fabricate(:leader, groups: [])
      post.expects(:embedded_media_count).returns(2)
      validator.max_embedded_media_validator(post)
      expect(post.errors.count).to be > 0
    end

    it "accepts moderator posts" do
      post.acting_user = Fabricate(:moderator)
      post.expects(:embedded_media_count).never
      validator.max_embedded_media_validator(post)
      expect(post.errors.count).to be(0)
    end

    it "accepts admin posts" do
      post.acting_user = Fabricate(:admin)
      post.expects(:embedded_media_count).never
      validator.max_embedded_media_validator(post)
      expect(post.errors.count).to be(0)
    end
  end

  describe "media_review_edit_validator" do
    fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }

    let(:image) { "![image|690x400](/images/a.png)" }

    before { SiteSetting.skip_review_media_groups = Group::AUTO_GROUPS[:trust_level_4] }

    def edit(raw, to:, by: user, topic: self.topic)
      post = Fabricate(:post, topic:, user:, raw:)
      post.raw = to
      post.acting_user = by
      validator.media_review_edit_validator(post)
      post.errors
    end

    it "rejects edits adding media that needs review" do
      expect(edit("hello world", to: "hello world #{image}")).to be_present
      expect(
        edit(
          "<picture><img src='/a.png'></picture>",
          to: "<picture><source srcset='/b.png'><img src='/a.png'></picture>",
        ),
      ).to be_present
    end

    it "rejects inlining a link that was never embedded" do
      url = "https://example.com/picture"
      Oneboxer.stubs(:cached_onebox).with(url).returns(Onebox::Engine::ImageOnebox.new(url).to_html)

      expect(edit(url, to: "#{url}\n\n![](#{url})")).to be_present
    end

    it "rejects wrapping existing media in a media onebox link" do
      edited = "<a class='onebox' href='https://example.com/new.png'><img src='/a.png'></a>"

      expect(edit("<img src='/a.png'>", to: edited)).to be_present
    end

    it "rejects wrapping existing media in a media onebox link through inline elements" do
      edited = "<a class='onebox' href='https://example.com/new.png'><b><img src='/a.png'></b></a>"

      expect(edit("<img src='/a.png'>", to: edited)).to be_present
    end

    it "accepts edits keeping the existing media" do
      raw = "hello world #{image}"
      edited = "hello world, how are you? #{image.sub("image|690x400", "photo|345x200")}"

      expect(edit(raw, to: edited)).to be_empty
    end

    it "accepts new posts, and edits from users who skip media review, staff, bots, and in personal messages" do
      raw = "hello world"
      edited = "hello world #{image}"
      new_post = Fabricate.build(:post, topic:, user:, raw: edited)
      validator.media_review_edit_validator(new_post)

      expect(new_post.errors).to be_empty
      expect(edit(raw, to: edited, by: Fabricate(:trust_level_4))).to be_empty
      expect(edit(raw, to: edited, by: Fabricate(:moderator))).to be_empty
      expect(edit(raw, to: edited, by: Fabricate(:bot))).to be_empty
      expect(edit(raw, to: edited, topic: Fabricate(:private_message_topic))).to be_empty
    end
  end

  describe "max_attachments_validator" do
    fab!(:new_user, :newuser)

    before { SiteSetting.newuser_max_attachments = 2 }

    it "rejects new users exceeding the attachment limit" do
      post.acting_user = new_user
      post.expects(:attachment_count).returns(3)
      validator.max_attachments_validator(post)
      expect(post.errors.count).to be > 0
    end

    it "accepts new users within the attachment limit" do
      post.acting_user = new_user
      post.expects(:attachment_count).returns(2)
      validator.max_attachments_validator(post)
      expect(post.errors.count).to be(0)
    end

    it "exempts moderators from the attachment limit" do
      post.acting_user = Fabricate(:moderator)
      post.expects(:attachment_count).never
      validator.max_attachments_validator(post)
      expect(post.errors.count).to be(0)
    end

    it "exempts admins from the attachment limit" do
      post.acting_user = Fabricate(:admin)
      post.expects(:attachment_count).never
      validator.max_attachments_validator(post)
      expect(post.errors.count).to be(0)
    end
  end

  describe "max_links_validator" do
    fab!(:new_user, :newuser)

    before { SiteSetting.newuser_max_links = 2 }

    it "rejects new users exceeding the link limit" do
      post.acting_user = new_user
      post.stubs(:link_count).returns(3)
      validator.max_links_validator(post)
      expect(post.errors.count).to be > 0
    end

    it "accepts new users within the link limit" do
      post.acting_user = new_user
      post.stubs(:link_count).returns(2)
      validator.max_links_validator(post)
      expect(post.errors.count).to be(0)
    end
  end

  describe "force_edit_last_validator" do
    fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
    fab!(:other_user, :user)
    fab!(:topic)

    before { SiteSetting.max_consecutive_replies = 2 }

    it "allows the original poster to post" do
      [user, user, user, other_user, user, user, user].each_with_index do |u, i|
        post = Post.new(user: u, topic: topic, raw: "post number #{i}")
        validator.force_edit_last_validator(post)
        expect(post.errors.count).to eq(0)
        post.save!
      end
    end

    it "allows category moderators to post more than two consecutive replies" do
      SiteSetting.enable_category_group_moderation = true
      group = Fabricate(:group)
      GroupUser.create(group: group, user: user)
      category = Fabricate(:category)
      Fabricate(:category_moderation_group, category:, group:)
      topic.update!(category: category)

      Post.create!(user: other_user, topic: topic, raw: "post number 1", post_number: 1)
      Post.create!(user: user, topic: topic, raw: "post number 2", post_number: 2)
      Post.create!(user: user, topic: topic, raw: "post number 3", post_number: 3)

      post = Post.new(user: user, topic: topic, raw: "post number 4", post_number: 4)
      validator.force_edit_last_validator(post)
      expect(post.errors.count).to eq(0)
    end

    it "rejects more than two consecutive replies" do
      Post.create!(user: user, topic: topic, raw: "post number 2", post_number: 2)
      Post.create!(user: user, topic: topic, raw: "post number 3", post_number: 3)
      Post.create!(user: other_user, topic: topic, raw: "post number 1", post_number: 1)

      post = Post.new(user: user, topic: topic, raw: "post number 4", post_number: 4)
      validator.force_edit_last_validator(post)
      expect(post.errors.count).to eq(1)
    end

    it "allows editing regardless of consecutive replies" do
      post = Fabricate(:post, user: user, topic: topic)
      post = Fabricate(:post, user: user, topic: topic)

      revisor = PostRevisor.new(post)
      revisor.revise!(post.user, raw: "hello world123456789")
    end

    it "allows posting more than two replies" do
      3.times do
        post = Fabricate(:post, user: user, topic: topic)
        Fabricate(:post, user: other_user, topic: topic)
        validator.force_edit_last_validator(post)
        expect(post.errors.count).to eq(0)
      end
    end
  end

  shared_examples "almost no validations" do
    it "skips most validations" do
      validator.expects(:post_body_validator).never
      validator.expects(:max_posts_validator).never
      validator.expects(:unique_post_validator).never
      validator.expects(:max_mention_validator).never
      validator.expects(:max_embedded_media_validator).never
      validator.expects(:max_attachments_validator).never
      validator.expects(:max_links_validator).never
      validator.expects(:force_edit_last_validator).never
      validator.validate(post)
    end
  end

  describe "admin editing a static page" do
    before do
      post.acting_user = build(:admin)
      SiteSetting.tos_topic_id = post.topic_id
    end

    include_examples "almost no validations"
  end

  describe "staged user" do
    before { post.acting_user = build(:user, staged: true) }

    include_examples "almost no validations"
  end
end
