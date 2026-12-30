# frozen_string_literal: true

require "new_post_manager"

RSpec.describe NewPostManager do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:topic) { Fabricate(:topic, user: user) }

  describe "default action for regular posts" do
    it "creates the post by default" do
      manager = NewPostManager.new(user, raw: "this is a new post", topic_id: topic.id)
      result = manager.perform

      expect(result.action).to eq(:create_post)
      expect(result).to be_success
      expect(result.post).to be_present
      expect(result.post).to be_a(Post)
    end
  end

  describe "default action for private messages" do
    fab!(:other_user, :user)

    it "doesn't enqueue private messages" do
      SiteSetting.approve_unless_allowed_groups = "1|2|14"

      manager =
        NewPostManager.new(
          user,
          raw: "this is a new post",
          title: "this is a new title",
          archetype: Archetype.private_message,
          target_usernames: other_user.username,
        )

      result = manager.perform

      expect(result.action).to eq(:create_post)
      expect(result).to be_success
      expect(result.post).to be_present
      expect(result.post.topic.private_message?).to eq(true)
      expect(result.post).to be_a(Post)

      # It doesn't enqueue replies to the private message either
      manager = NewPostManager.new(user, raw: "this is a new reply", topic_id: result.post.topic_id)

      result = manager.perform

      expect(result.action).to eq(:create_post)
      expect(result).to be_success
      expect(result.post).to be_present
      expect(result.post.topic.private_message?).to eq(true)
      expect(result.post).to be_a(Post)
    end

    it "doesn't enqueue topic if it doesn't meet the tag restrictions of the category" do
      tag1 = Fabricate(:tag)
      tag2 = Fabricate(:tag)
      tag3 = Fabricate(:tag)
      tag_group = Fabricate(:tag_group, tags: [tag2])
      category = Fabricate(:category, tags: [tag1], tag_groups: [tag_group])
      category.require_topic_approval = true
      category.save!

      manager =
        NewPostManager.new(
          user,
          raw: "this is a new post",
          title: "this is a new post",
          category: category.id,
          tags: [tag1.name, tag3.name],
        )
      result = manager.perform
      expect(result.success?).to eq(false)
      expect(result.reviewable.persisted?).to eq(false)
      expect(result.errors.full_messages).to contain_exactly(
        I18n.t(
          "tags.forbidden.category_does_not_allow_tags",
          count: 1,
          category: category.name,
          tags: tag3.name,
        ),
      )

      manager =
        NewPostManager.new(
          user,
          raw: "this is a new post",
          title: "this is a new post",
          category: category.id,
          tags: [tag2.name, tag3.name],
        )
      result = manager.perform
      expect(result.success?).to eq(false)
      expect(result.reviewable.persisted?).to eq(false)
      expect(result.errors.full_messages).to contain_exactly(
        I18n.t(
          "tags.forbidden.category_does_not_allow_tags",
          count: 1,
          category: category.name,
          tags: tag3.name,
        ),
      )
    end
  end

  describe "default handler" do
    let(:manager) { NewPostManager.new(user, raw: "this is new post content", topic_id: topic.id) }

    context "with the settings zeroed out" do
      before do
        SiteSetting.approve_post_count = 0
        SiteSetting.approve_unless_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      end

      it "doesn't return a result action" do
        result = NewPostManager.default_handler(manager)
        expect(NewPostManager.queue_enabled?).to eq(false)
        expect(result).to eq(nil)
      end
    end

    context "with basic post/topic count restrictions" do
      before { SiteSetting.approve_post_count = 1 }

      it "works with a correct `user_stat.post_count`" do
        result = NewPostManager.default_handler(manager)
        expect(result.action).to eq(:enqueued)
        expect(result.reason).to eq(:post_count)

        manager.user.user_stat.update(post_count: 1)
        result = NewPostManager.default_handler(manager)
        expect(result).to eq(nil)
      end

      it "works with a correct `user_stat.topic_count`" do
        result = NewPostManager.default_handler(manager)
        expect(result.action).to eq(:enqueued)
        expect(result.reason).to eq(:post_count)

        manager.user.user_stat.update(topic_count: 1)
        result = NewPostManager.default_handler(manager)
        expect(result).to eq(nil)
      end
    end

    context "with a high approval post count and TL0" do
      before do
        SiteSetting.approve_post_count = 100
        topic.user.trust_level = 0
      end

      it "returns an enqueue result" do
        result = NewPostManager.default_handler(manager)
        expect(NewPostManager.queue_enabled?).to eq(true)
        expect(result.action).to eq(:enqueued)
        expect(result.reason).to eq(:post_count)
      end
    end

    context "when the post is enqueued from a draft" do
      before do
        SiteSetting.approve_post_count = 100
        topic.user.trust_level = 0
      end

      it "preserves a newer draft when an older version is queued" do
        Draft.set(user, topic.draft_key, 0, { reply: "this is new post content" }.to_json)
        newer = { reply: "unsubmitted edits from another tab" }.to_json
        sequence = Draft.set(user, topic.draft_key, 0, newer)
        manager =
          NewPostManager.new(
            user,
            raw: "this is new post content",
            topic_id: topic.id,
            draft_key: topic.draft_key,
            advance_draft: true,
          )

        result = NewPostManager.default_handler(manager)

        expect(result.action).to eq(:enqueued)
        expect { Draft.clear(user, topic.draft_key, 0, permanent: true) }.to raise_error(
          Draft::OutOfSequence,
        )
        expect(Draft.get(user, topic.draft_key, sequence)).to eq(newer)
      end
    end

    context "with a high approval post count and TL1" do
      before do
        SiteSetting.approve_post_count = 100
        topic.user.trust_level = 1
      end

      it "returns an enqueue result" do
        result = NewPostManager.default_handler(manager)
        expect(NewPostManager.queue_enabled?).to eq(true)
        expect(result.action).to eq(:enqueued)
        expect(result.reason).to eq(:post_count)
      end
    end

    context "with a high approval post count, but TL2" do
      before do
        SiteSetting.approve_post_count = 100
        user.update!(trust_level: 2)
      end

      it "returns an enqueue result" do
        result = NewPostManager.default_handler(manager)
        expect(result).to be_nil
      end
    end

    context "with a high approval post count and secure category" do
      it "does not create topic" do
        SiteSetting.approve_post_count = 100
        user = Fabricate(:user)
        category_group = Fabricate(:category_group, permission_type: 2)
        Fabricate(:group_user, group: category_group.group, user_id: user.id)

        manager =
          NewPostManager.new(
            user,
            raw: "this is a new topic",
            title: "Let's start a new topic!",
            category: category_group.category_id,
          )

        expect(manager.perform.errors["base"][0]).to eq(I18n.t("js.errors.reasons.forbidden"))
      end
    end

    context "with a high trust level setting" do
      before { SiteSetting.approve_unless_allowed_groups = Group::AUTO_GROUPS[:trust_level_4] }

      it "returns an enqueue result" do
        result = NewPostManager.default_handler(manager)
        expect(NewPostManager.queue_enabled?).to eq(true)
        expect(result.action).to eq(:enqueued)
        expect(result.reason).to eq(:group)
      end
    end

    context "with uncategorized disabled, and approval" do
      before do
        SiteSetting.allow_uncategorized_topics = false
        SiteSetting.approve_unless_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
      end

      it "returns an enqueue result" do
        npm =
          NewPostManager.new(
            user,
            title: "this is a new topic title",
            raw: "this is the raw content",
            category: Fabricate(:category).id,
          )

        result = NewPostManager.default_handler(npm)
        expect(NewPostManager.queue_enabled?).to eq(true)
        expect(result.action).to eq(:enqueued)
        expect(result.errors).to be_blank
      end
    end

    context "with staged moderation setting enabled" do
      before do
        SiteSetting.approve_unless_staged = true
        user.update!(staged: true)
      end

      it "returns an enqueue result" do
        result = NewPostManager.default_handler(manager)
        expect(NewPostManager.queue_enabled?).to eq(true)
        expect(result.action).to eq(:enqueued)
        expect(result.reason).to eq(:staged)
      end
    end

    context "with a high trust level setting for new topics but post responds to existing topic" do
      before do
        SiteSetting.approve_new_topics_unless_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
      end

      it "doesn't return a result action" do
        result = NewPostManager.default_handler(manager)
        expect(result).to eq(nil)
      end
    end

    context "with a fast typer" do
      before do
        user.update!(trust_level: 0)
        SiteSetting.notify_mods_when_user_silenced = true
      end

      it "adds the silence reason in the system locale" do
        manager = build_manager_with("this is new post content")

        I18n.with_locale(:fr) do # Simulate french user
          expect { NewPostManager.default_handler(manager) }.to change { user.silenced? }.to(
            true,
          ).and change { user.silence_reason }.to(
                  I18n.t("user.new_user_typed_too_fast", locale: :en),
                ).and change {
                        Topic.where(
                          "subtype = 'system_message' AND title LIKE '%silenced%' AND excerpt LIKE '%Reason: New user typed too fast%'",
                        ).count
                      }.by(1)
        end
      end

      it "links the silence staff action log entry to the queued post" do
        manager = build_manager_with("this is new post content")

        result = NewPostManager.default_handler(manager)

        history =
          UserHistory.where(
            action: UserHistory.actions[:silence_user],
            target_user_id: user.id,
          ).last
        expect(history.reviewable_id).to eq(result.reviewable.id)
      end

      it "runs the watched words check before checking if the user is a fast typer" do
        Fabricate(:watched_word, word: "darn", action: WatchedWord.actions[:require_approval])
        manager = build_manager_with("this is darn new post content")

        result = NewPostManager.default_handler(manager)

        expect(result.action).to eq(:enqueued)
        expect(result.reason).to eq(:watched_word)
      end

      def build_manager_with(raw)
        NewPostManager.new(user, raw: raw, topic_id: topic.id, first_post_checks: true)
      end
    end

    context "with media" do
      let(:empty_image_sizes) { {} }
      let(:manager_opts) do
        {
          raw: "this is new post content",
          topic_id: topic.id,
          first_post_checks: false,
          image_sizes: {
            "http://localhost:3000/uploads/default/original/1X/652fc9667040b1b89dc4d9b061a823ddb3c0cef0.jpeg" => {
              "width" => "500",
              "height" => "500",
            },
          },
        }
      end

      before { user.change_trust_level!(TrustLevel[0]) }

      it "queues the post for review because it contains embedded media" do
        SiteSetting.skip_review_media_groups = Group::AUTO_GROUPS[:trust_level_1]
        manager = NewPostManager.new(user, manager_opts)

        result = NewPostManager.default_handler(manager)

        expect(result.action).to eq(:enqueued)
        expect(result.reason).to eq(:contains_media)
      end

      it "queues an image for review when image dimensions are missing" do
        SiteSetting.skip_review_media_groups = Group::AUTO_GROUPS[:trust_level_1]
        manager =
          NewPostManager.new(
            user,
            manager_opts.merge(
              raw: "![image](upload://abcdefghijklmnopqrstuvwx.jpeg)",
              image_sizes: empty_image_sizes,
            ),
          )

        result = NewPostManager.default_handler(manager)

        expect(result.action).to eq(:enqueued)
        expect(result.reason).to eq(:contains_media)
      end

      it "queues embedded video for review when image dimensions are missing" do
        SiteSetting.skip_review_media_groups = Group::AUTO_GROUPS[:trust_level_1]
        manager =
          NewPostManager.new(
            user,
            manager_opts.merge(
              raw:
                '<video controls><source src="https://example.com/video.mp4" type="video/mp4"></video>',
              image_sizes: empty_image_sizes,
            ),
          )

        result = NewPostManager.default_handler(manager)

        expect(result.action).to eq(:enqueued)
        expect(result.reason).to eq(:contains_media)
      end

      it "does not queue plain text or emoji when image dimensions are missing" do
        SiteSetting.skip_review_media_groups = Group::AUTO_GROUPS[:trust_level_1]
        results =
          ["plain text without media", "content with an emoji :mask:"].map do |raw|
            manager =
              NewPostManager.new(user, manager_opts.merge(raw: raw, image_sizes: empty_image_sizes))
            NewPostManager.default_handler(manager)
          end

        expect(results).to eq([nil, nil])
      end

      it "does not enqueue the post if the poster is a trusted user" do
        SiteSetting.skip_review_media_groups = Group::AUTO_GROUPS[:trust_level_0]
        manager = NewPostManager.new(user, manager_opts)

        result = NewPostManager.default_handler(manager)

        expect(result).to be_nil
      end
    end
  end

  describe "new topic handler" do
    let(:manager) do
      NewPostManager.new(user, raw: "this is new topic content", title: "new topic title")
    end

    context "with a high trust level setting for new topics" do
      before do
        SiteSetting.approve_new_topics_unless_allowed_groups = Group::AUTO_GROUPS[:trust_level_4]
      end

      it "returns an enqueue result" do
        result = NewPostManager.default_handler(manager)
        expect(NewPostManager.queue_enabled?).to eq(true)
        expect(result.action).to eq(:enqueued)
        expect(result.reason).to eq(:new_topics_unless_allowed_groups)
      end
    end
  end

  describe "extensibility priority" do
    after { NewPostManager.clear_handlers! }

    let(:default_handler) { NewPostManager.method(:default_handler) }

    it "adds in order by default" do
      handler = -> { nil }

      NewPostManager.add_handler(&handler)
      expect(NewPostManager.handlers).to eq([handler])
    end

    it "can be added in high priority" do
      a = -> { nil }
      b = -> { nil }
      c = -> { nil }

      NewPostManager.add_handler(100, &a)
      NewPostManager.add_handler(50, &b)
      NewPostManager.add_handler(101, &c)
      expect(NewPostManager.handlers).to eq([c, a, b])
    end
  end

  describe "extensibility" do
    before do
      @counter = 0

      @counter_handler =
        lambda do |manager|
          result = nil
          if manager.args[:raw] == "this post increases counter"
            @counter += 1
            result = NewPostResult.new(:counter, true)
          end

          result
        end

      @queue_handler = ->(manager) do
        manager.args[:raw] =~ /queue me/ ? manager.enqueue("default") : nil
      end

      NewPostManager.add_handler(&@counter_handler)
      NewPostManager.add_handler(&@queue_handler)
    end

    after { NewPostManager.clear_handlers! }

    it "has a queue enabled" do
      expect(NewPostManager.queue_enabled?).to eq(true)
    end

    it "calls custom handlers" do
      manager = NewPostManager.new(user, raw: "this post increases counter", topic_id: topic.id)

      result = manager.perform

      expect(result.action).to eq(:counter)
      expect(result).to be_success
      expect(result.post).to be_blank
      expect(@counter).to be(1)
      expect(Reviewable.list_for(Discourse.system_user).count).to be(0)
    end

    it "calls custom enqueuing handlers" do
      SiteSetting.tagging_enabled = true
      SiteSetting.create_tag_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]
      SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_0]

      manager =
        NewPostManager.new(
          topic.user,
          raw: "to the handler I say enqueue me!",
          title: "this is the title of the queued post",
          tags: %w[hello world],
          category: topic.category_id,
        )

      result = manager.perform

      reviewable = result.reviewable

      expect(reviewable).to be_present
      expect(reviewable.payload["title"]).to eq("this is the title of the queued post")
      expect(reviewable.reviewable_scores).to be_present
      expect(reviewable.force_review).to eq(true)
      expect(reviewable.reviewable_by_moderator?).to eq(true)
      expect(reviewable.category).to be_present
      expect(reviewable.payload["tags"]).to eq(%w[hello world])
      expect(result.action).to eq(:enqueued)
      expect(result).to be_success
      expect(result.pending_count).to eq(1)
      expect(result.post).to be_blank
      expect(Reviewable.list_for(Discourse.system_user).count).to eq(1)
      expect(@counter).to be(0)

      reviewable.perform(Discourse.system_user, :approve_post)

      manager =
        NewPostManager.new(
          topic.user,
          raw: "another post by this user queue me",
          topic_id: topic.id,
        )
      result = manager.perform
      reviewable = result.reviewable

      expect(reviewable.topic).to be_present
      expect(reviewable.category).to be_present
      expect(result.pending_count).to eq(1)
    end

    it "if nothing returns a result it creates a post" do
      manager = NewPostManager.new(user, raw: "this is a new post", topic_id: topic.id)

      result = manager.perform

      expect(result.action).to eq(:create_post)
      expect(result).to be_success
      expect(result.post).to be_present
      expect(@counter).to be(0)
    end
  end

  describe "#enqueue" do
    fab!(:category)
    fab!(:user) { Fabricate(:user, trust_level: TrustLevel[2]) }
    fab!(:staff_tag) { Fabricate(:tag, name: "enqueue-staff") }

    before do
      SiteSetting.tagging_enabled = true
      SiteSetting.tag_topic_allowed_groups = Group::AUTO_GROUPS[:trust_level_1]
      Fabricate(
        :tag_group,
        permissions: {
          "staff" => TagGroupPermission.permission_types[:full],
        },
        tags: [staff_tag],
      )
    end

    it "rejects enqueueing a topic with a disallowed tag without leaking hidden tag names" do
      other_category = Fabricate(:category)
      other_category.update!(allowed_tags: [staff_tag.name])

      manager =
        NewPostManager.new(
          user,
          raw: "Queued topic body with restricted tag.",
          title: "Queued topic with restricted tag",
          category: category.id,
          tags: [{ id: staff_tag.id }],
        )

      result = manager.enqueue(:needs_approval)

      expect(result).not_to be_success
      expect(result.reviewable).not_to be_persisted
      expect(result.errors.full_messages.join).not_to include(staff_tag.name)
    end
  end

  describe "user needs approval?" do
    fab!(:user) { Fabricate(:user, trust_level: TrustLevel[0]) }

    it "handles post_needs_approval? correctly" do
      user.user_stat = UserStat.new(post_count: 0, new_since: DateTime.now)
      u = user
      default = NewPostManager.new(u, {})
      expect(NewPostManager.post_needs_approval?(default)).to eq(:skip)

      with_check = NewPostManager.new(u, first_post_checks: true)
      expect(NewPostManager.post_needs_approval?(with_check)).to eq(:fast_typer)

      u.user_stat.post_count = 1
      with_check_and_post = NewPostManager.new(u, first_post_checks: true)
      expect(NewPostManager.post_needs_approval?(with_check_and_post)).to eq(:skip)

      u.user_stat.post_count = 0
      u.trust_level = 1
      with_check_tl1 = NewPostManager.new(u, first_post_checks: true)
      expect(NewPostManager.post_needs_approval?(with_check_tl1)).to eq(:skip)
    end
  end

  context "when posting in the category requires approval" do
    fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
    fab!(:review_group, :group)
    fab!(:posting_review_group, :group)
    fab!(:category)
    fab!(:category_moderation_group) do
      Fabricate(:category_moderation_group, category:, group: review_group)
    end

    context "when new topics require approval" do
      before do
        SiteSetting.tagging_enabled = true
        category.require_topic_approval = true
        category.save
      end

      it "enqueues new topics" do
        manager =
          NewPostManager.new(
            user,
            raw: "this is a new topic",
            title: "Let's start a new topic!",
            category: category.id,
          )

        result = manager.perform
        expect(result.action).to eq(:enqueued)
        expect(result.reason).to eq(:category)
      end

      it "does not enqueue the topic when the poster is a category group moderator" do
        SiteSetting.enable_category_group_moderation = true
        review_group.users << user

        manager =
          NewPostManager.new(
            user,
            raw: "this is a new topic",
            title: "Let's start a new topic!",
            category: category.id,
          )

        result = manager.perform
        expect(result.action).to eq(:create_post)
        expect(result).to be_success
      end

      context "when the category has tagging rules" do
        context "when there is a minimum number of tags required for the category" do
          before { category.update(minimum_required_tags: 1) }

          it "errors when there are no tags provided" do
            manager =
              NewPostManager.new(
                user,
                raw: "this is a new topic",
                title: "Let's start a new topic!",
                category: category.id,
              )

            result = manager.perform
            expect(result.action).to eq(:enqueued)
            expect(result.errors.full_messages).to include(
              I18n.t("tags.minimum_required_tags", count: category.minimum_required_tags),
            )
          end

          it "enqueues the topic if there are tags provided" do
            tag = Fabricate(:tag)
            manager =
              NewPostManager.new(
                user,
                raw: "this is a new topic",
                title: "Let's start a new topic!",
                category: category.id,
                tags: [tag.name],
              )

            result = manager.perform
            expect(result.action).to eq(:enqueued)
            expect(result.reason).to eq(:category)
          end
        end

        context "when there is a minimum number of tags required from a certain tag group for the category" do
          let(:tag_group) { Fabricate(:tag_group) }
          let(:tag) { Fabricate(:tag) }

          before do
            TagGroupMembership.create(tag: tag, tag_group: tag_group)
            category.update(
              category_required_tag_groups: [
                CategoryRequiredTagGroup.new(tag_group: tag_group, min_count: 1),
              ],
            )
          end

          it "errors when there are no tags from the group provided" do
            manager =
              NewPostManager.new(
                user,
                raw: "this is a new topic",
                title: "Let's start a new topic!",
                category: category.id,
              )

            result = manager.perform
            expect(result.action).to eq(:enqueued)
            expect(result.errors.full_messages).to include(
              I18n.t(
                "tags.required_tags_from_group",
                count: category.category_required_tag_groups.first.min_count,
                tag_group_name: category.category_required_tag_groups.first.tag_group.name,
                tags: tag.name,
              ),
            )
          end

          it "enqueues the topic if there are tags provided" do
            manager =
              NewPostManager.new(
                user,
                raw: "this is a new topic",
                title: "Let's start a new topic!",
                category: category.id,
                tags: [tag.name],
              )

            result = manager.perform
            expect(result.action).to eq(:enqueued)
            expect(result.reason).to eq(:category)
          end
        end
      end

      it "creates the post when the user is in the exempt group and category's posting review mode is everyone_except" do
        posting_review_group.add(user)
        category.update!(
          topic_posting_review_mode: :everyone_except,
          topic_posting_review_group_ids: [posting_review_group.id],
        )

        result =
          NewPostManager.new(
            user,
            raw: "this is a new topic",
            title: "Let's start a new topic!",
            category: category.id,
          ).perform

        expect(result.action).to eq(:create_post)
      end

      it "enqueues when the user is not in the exempt group and category's posting review mode is everyone_except" do
        category.update!(
          topic_posting_review_mode: :everyone_except,
          topic_posting_review_group_ids: [posting_review_group.id],
        )

        result =
          NewPostManager.new(
            user,
            raw: "this is a new topic",
            title: "Let's start a new topic!",
            category: category.id,
          ).perform

        expect(result.action).to eq(:enqueued)
        expect(result.reason).to eq(:category)
      end

      it "enqueues when the user is in the listed group and category's posting review mode is no_one_except" do
        posting_review_group.add(user)
        category.update!(
          topic_posting_review_mode: :no_one_except,
          topic_posting_review_group_ids: [posting_review_group.id],
        )

        result =
          NewPostManager.new(
            user,
            raw: "this is a new topic",
            title: "Let's start a new topic!",
            category: category.id,
          ).perform

        expect(result.action).to eq(:enqueued)
        expect(result.reason).to eq(:category)
      end

      it "creates the post when the user is not in the listed group and category's posting review mode is no_one_except" do
        category.update!(
          topic_posting_review_mode: :no_one_except,
          topic_posting_review_group_ids: [posting_review_group.id],
        )

        result =
          NewPostManager.new(
            user,
            raw: "this is a new topic",
            title: "Let's start a new topic!",
            category: category.id,
          ).perform

        expect(result.action).to eq(:create_post)
      end
    end

    context "when new posts require approval" do
      let!(:topic) { Fabricate(:topic, category: category) }

      before do
        category.require_reply_approval = true
        category.save
      end

      it "enqueues new posts" do
        manager = NewPostManager.new(user, raw: "this is a new post", topic_id: topic.id)

        result = manager.perform
        expect(result.action).to eq(:enqueued)
        expect(result.reason).to eq(:category)
      end

      it "doesn't blow up with invalid topic_id" do
        expect do
          manager = NewPostManager.new(user, raw: "this is a new topic", topic_id: 97_546)
          expect(manager.perform.action).to eq(:create_post)
        end.not_to raise_error
      end

      it "does not enqueue the post when the poster is a category group moderator" do
        SiteSetting.enable_category_group_moderation = true
        review_group.users << user

        manager = NewPostManager.new(user, raw: "this is a new post", topic_id: topic.id)

        result = manager.perform
        expect(result.action).to eq(:create_post)
        expect(result).to be_success
      end

      it "creates the post when the user is in the exempt group and category's posting review mode is everyone_except" do
        posting_review_group.add(user)
        category.update!(
          reply_posting_review_mode: :everyone_except,
          reply_posting_review_group_ids: [posting_review_group.id],
        )

        result = NewPostManager.new(user, raw: "this is a new post", topic_id: topic.id).perform

        expect(result.action).to eq(:create_post)
      end

      it "enqueues when the user is not in the exempt group and category's posting review mode is everyone_except" do
        category.update!(
          reply_posting_review_mode: :everyone_except,
          reply_posting_review_group_ids: [posting_review_group.id],
        )

        result = NewPostManager.new(user, raw: "this is a new post", topic_id: topic.id).perform

        expect(result.action).to eq(:enqueued)
        expect(result.reason).to eq(:category)
      end

      it "enqueues when the user is in the listed group and category's posting review mode is no_one_except" do
        posting_review_group.add(user)
        category.update!(
          reply_posting_review_mode: :no_one_except,
          reply_posting_review_group_ids: [posting_review_group.id],
        )

        result = NewPostManager.new(user, raw: "this is a new post", topic_id: topic.id).perform

        expect(result.action).to eq(:enqueued)
        expect(result.reason).to eq(:category)
      end

      it "creates the post when the user is not in the listed group and category's posting review mode is no_one_except" do
        category.update!(
          reply_posting_review_mode: :no_one_except,
          reply_posting_review_group_ids: [posting_review_group.id],
        )

        result = NewPostManager.new(user, raw: "this is a new post", topic_id: topic.id).perform

        expect(result.action).to eq(:create_post)
      end
    end
  end

  describe "via email" do
    let(:manager) do
      NewPostManager.new(
        topic.user,
        raw: "this is emailed content",
        topic_id: topic.id,
        via_email: true,
        raw_email: "raw email contents",
      )
    end

    before do
      SiteSetting.approve_post_count = 100
      topic.user.trust_level = 0
    end

    it "stores via_email and raw_email in the enqueued post" do
      result = manager.perform
      expect(result.action).to eq(:enqueued)
      expect(result.reviewable).to be_present
      expect(result.reviewable.payload["via_email"]).to eq(true)
      expect(result.reviewable.payload["raw_email"]).to eq("raw email contents")

      post = result.reviewable.perform(Discourse.system_user, :approve_post).created_post
      expect(post.via_email).to eq(true)
      expect(post.raw_email).to eq("raw email contents")
    end
  end

  describe "via email with a spam failure" do
    let(:user) { Fabricate(:user, refresh_auto_groups: true) }
    let(:admin) { Fabricate(:admin) }

    before { SiteSetting.notify_mods_when_user_silenced = true }

    it "silences users if its their first post" do
      manager =
        NewPostManager.new(
          user,
          raw: "this is emailed content",
          via_email: true,
          raw_email: "raw email contents",
          email_spam: true,
          first_post_checks: true,
        )

      expect { @result = manager.perform }.to change { user.silenced? }.to(true).and change {
              Topic.where(
                "subtype = 'system_message' AND title LIKE '%silenced%' AND excerpt LIKE '%first email was flagged as spam%'",
              ).count
            }.by(1)
      expect(@result.action).to eq(:enqueued)
    end

    it "doesn't silence or enqueue exempt users" do
      manager =
        NewPostManager.new(
          admin,
          raw: "this is emailed content",
          via_email: true,
          raw_email: "raw email contents",
          email_spam: true,
          first_post_checks: true,
        )

      result = manager.perform
      expect(result.action).to eq(:create_post)
      expect(admin.silenced?).to be(false)
    end
  end

  describe "via email with an authentication results failure" do
    let(:user) { Fabricate(:user, refresh_auto_groups: true) }
    let(:admin) { Fabricate(:admin) }

    it "doesn't silence users" do
      manager =
        NewPostManager.new(
          user,
          raw: "this is emailed content",
          via_email: true,
          raw_email: "raw email contents",
          email_auth_res_action: :enqueue,
          first_post_checks: true,
        )

      result = manager.perform
      expect(result.action).to eq(:enqueued)
      expect(user.silenced?).to be(false)
    end

    it "still enqueues exempt users" do
      manager =
        NewPostManager.new(
          admin,
          raw: "this is emailed content",
          via_email: true,
          raw_email: "raw email contents",
          email_auth_res_action: :enqueue,
        )

      result = manager.perform
      expect(result.action).to eq(:enqueued)
      expect(user.silenced?).to be(false)
    end
  end

  describe "private message via email" do
    it "doesn't enqueue authentication results failure" do
      manager =
        NewPostManager.new(
          topic.user,
          raw: "this is emailed content",
          archetype: Archetype.private_message,
          via_email: true,
          raw_email: "raw email contents",
          email_auth_res_action: :enqueue,
        )

      result = manager.perform
      expect(result.action).to eq(:create_post)
    end

    it "doesn't enqueue spam failure" do
      manager =
        NewPostManager.new(
          topic.user,
          raw: "this is emailed content",
          archetype: Archetype.private_message,
          via_email: true,
          raw_email: "raw email contents",
          email_spam: true,
        )

      result = manager.perform
      expect(result.action).to eq(:create_post)
    end
  end

  describe "oversized raw handling" do
    around do |example|
      original_handlers = NewPostManager.sorted_handlers.dup
      example.run
    ensure
      NewPostManager.sorted_handlers.replace(original_handlers)
    end

    it "rejects an oversized body before running handlers" do
      handler_called = false
      NewPostManager.add_handler(1) do |_manager|
        handler_called = true
        nil
      end

      result =
        NewPostManager.new(
          user,
          raw: "a" * (SiteSetting.max_post_length + 1),
          topic_id: topic.id,
        ).perform

      expect(result).not_to be_success
      expect(result.errors.full_messages.first).to include(
        "Body is limited to #{SiteSetting.max_post_length} characters",
      )
      expect(handler_called).to eq(false)
    end

    it "allows an admin to reply over max_post_length on a static doc topic" do
      SiteSetting.guidelines_topic_id = topic.id
      oversized = "The quick brown fox jumps over the lazy dog. " * 800

      result = NewPostManager.new(Fabricate(:admin), raw: oversized, topic_id: topic.id).perform

      expect(result).to be_success
      expect(result.post).to be_persisted
    end

    it "does not leak private system messages through oversized blank replies" do
      SiteSetting.max_post_length = 600
      system_pm =
        Fabricate(
          :private_message_topic,
          user: Discourse.system_user,
          topic_allowed_users: [
            Fabricate.build(:topic_allowed_user, user: Discourse.system_user),
            Fabricate.build(:topic_allowed_user, user: Fabricate(:user)),
          ],
        )
      outsider = Fabricate(:user, trust_level: TrustLevel[0])
      blank_oversized = " " * 601

      pm_result = NewPostManager.new(outsider, raw: blank_oversized, topic_id: system_pm.id).perform
      missing_result = NewPostManager.new(outsider, raw: blank_oversized, topic_id: -1).perform

      expect(pm_result).not_to be_success
      expect(pm_result.errors.full_messages).to eq(missing_result.errors.full_messages)
    end
  end
end
