# encoding: UTF-8
# frozen_string_literal: true

# TODO - test pinning, create_moderator_post

RSpec.describe TopicStatusUpdater do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:admin)

  it "retries a status change when an event listener fails" do
    topic = create_topic
    handler = proc { raise "Listener unavailable" }
    DiscourseEvent.on(:topic_status_updated, &handler)

    expect do described_class.new(topic, admin).update!("closed", true) end.to raise_error(
      "Listener unavailable",
    )
    expect(topic.reload).not_to be_closed

    DiscourseEvent.off(:topic_status_updated, &handler)
    events =
      DiscourseEvent.track_events(:topic_status_updated) do
        described_class.new(topic, admin).update!("closed", true)
      end

    expect(events.map { |event| event[:params] }).to eq(
      [[topic, "closed", true, { acting_user: admin }]],
    )
  ensure
    DiscourseEvent.off(:topic_status_updated, &handler) if handler
  end

  it "does not advance read state when a topic is automatically closed" do
    post =
      PostCreator.create(
        user,
        raw: "this is a test post 123 this is a test post",
        title: "hello world title",
      )
    # TODO needed so counts sync up, PostCreator really should not give back out-of-date Topic
    post.topic.set_or_create_timer(TopicTimer.types[:close], "10")
    post.topic.reload

    TopicStatusUpdater.new(post.topic, admin).update!("autoclosed", true)

    expect(post.topic.posts.count).to eq(2)

    # The autoclose small_action advances no counter, so the author's read state
    # stays on the original post.
    tu = TopicUser.find_by(user_id: user.id)
    expect(tu.last_read_post_number).to eq(1)
  end

  it "does not advance read state when a private message is closed" do
    recipient = Fabricate(:user)

    post =
      PostCreator.create(
        user,
        raw: "this is a private message",
        title: "private message title",
        archetype: Archetype.private_message,
        target_usernames: [recipient.username],
      )

    TopicUser.update_last_read(recipient, post.topic.id, 1, 1, 0)
    PostTiming.create!(topic: post.topic, post_number: 1, user: recipient, msecs: 1000)

    TopicStatusUpdater.new(post.topic, admin).update!("closed", true)

    # Should have 2 posts (original + close action)
    expect(post.topic.posts.count).to eq(2)

    # The close small_action advances no counter, so the recipient's read state
    # stays on the original post.
    tu = TopicUser.find_by(user: recipient, topic: post.topic)
    expect(tu.last_read_post_number).to eq(1)
  end

  it "does not post a custom message for a user who cannot reply" do
    group = Fabricate(:group, users: [user])
    category = Fabricate(:private_category, group:, permission_type: 3)
    topic = Fabricate(:topic, category:)

    expect do
      described_class.new(topic, user).update!("closed", true, message: "My own text")
    end.not_to change { topic.posts.count }
    expect(topic.reload).to be_closed
  end

  it "adds an autoclosed message" do
    topic = create_topic
    topic.set_or_create_timer(TopicTimer.types[:close], "10")

    TopicStatusUpdater.new(topic, admin).update!("autoclosed", true)

    last_post = topic.posts.last
    expect(last_post.post_type).to eq(Post.types[:small_action])
    expect(last_post.action_code).to eq("autoclosed.enabled")
    expect(last_post.raw).to eq(I18n.t("topic_statuses.autoclosed_enabled_minutes", count: 0))
  end

  it "triggers a DiscourseEvent with :manually when manually closing a topic" do
    topic = create_topic

    closure_type = nil
    captured_topic = nil
    updater = ->(t, type) do
      captured_topic = t
      closure_type = type
    end

    DiscourseEvent.on(:topic_closed, &updater)
    TopicStatusUpdater.new(topic, admin).update!("closed", true)
    DiscourseEvent.off(:topic_closed, &updater)

    expect(topic).to be_closed
    expect(captured_topic).to eq(topic)
    expect(closure_type).to eq(:manually)
  end

  it "triggers a DiscourseEvent with :automatically when auto-closing a topic" do
    topic = create_topic

    closure_type = nil
    captured_topic = nil
    updater = ->(t, type) do
      captured_topic = t
      closure_type = type
    end

    DiscourseEvent.on(:topic_closed, &updater)
    TopicStatusUpdater.new(topic, admin).update!("autoclosed", true)
    DiscourseEvent.off(:topic_closed, &updater)

    expect(topic).to be_closed
    expect(captured_topic).to eq(topic)
    expect(closure_type).to eq(:automatically)
  end

  it "adds an autoclosed message based on last post" do
    topic = create_topic
    Fabricate(:post, topic: topic)

    topic.set_or_create_timer(
      TopicTimer.types[:close],
      nil,
      based_on_last_post: true,
      duration_minutes: 600,
    )

    TopicStatusUpdater.new(topic, admin).update!("autoclosed", true)

    last_post = topic.posts.last
    expect(last_post.post_type).to eq(Post.types[:small_action])
    expect(last_post.action_code).to eq("autoclosed.enabled")
    expect(last_post.raw).to eq(
      I18n.t("topic_statuses.autoclosed_enabled_lastpost_hours", count: 10),
    )
  end

  describe "opening the topic" do
    it "opens the topic and deletes the timer" do
      topic = create_topic

      topic.set_or_create_timer(TopicTimer.types[:open], 10.hours.from_now)

      TopicStatusUpdater.new(topic, admin).update!("closed", false)
      timer = TopicTimer.find_by(topic: topic)
      expect(timer).to eq(nil)
    end

    context "when the category has auto close settings" do
      let(:topic) { create_topic }
      let(:based_on_last_post) { false }

      before do
        # auto close after 3 days, topic was created a day ago
        topic.update(
          category:
            Fabricate(
              :category,
              auto_close_hours: 72,
              auto_close_based_on_last_post: based_on_last_post,
            ),
          created_at: 1.day.ago,
        )
      end

      it "inherits auto close from the topic category, based on the created_at date of the topic" do
        # close the topic manually, and set a timer to automatically open
        TopicStatusUpdater.new(topic, admin).update!("closed", true)
        topic.set_or_create_timer(TopicTimer.types[:open], 10.hours.from_now)

        # manually open the topic. it has been 1 days since creation so the
        # topic should auto-close 2 days from now, the original auto close time
        TopicStatusUpdater.new(topic, admin).update!("closed", false)

        timer = TopicTimer.find_by(topic: topic)
        expect(timer).not_to eq(nil)
        expect(timer.execute_at).to be_within_one_second_of(topic.created_at + 72.hours)
      end

      it "does not inherit auto close from the topic category if it has already been X hours since topic creation" do
        topic.category.update(auto_close_hours: 1)

        # close the topic manually, and set a timer to automatically open
        TopicStatusUpdater.new(topic, admin).update!("closed", true)
        topic.set_or_create_timer(TopicTimer.types[:open], 10.hours.from_now)

        # manually open the topic. it has been over a day since creation and
        # the auto close hours was 1 so a new timer should not be made
        TopicStatusUpdater.new(topic, admin).update!("closed", false)

        timer = TopicTimer.find_by(topic: topic)
        expect(timer).to eq(nil)
      end

      context "when category setting is based_on_last_post" do
        let(:based_on_last_post) { true }

        it "inherits auto close from the topic category, using the duration because the close is based_on_last_post" do
          # close the topic manually, and set a timer to automatically open
          TopicStatusUpdater.new(topic, admin).update!("closed", true)
          topic.set_or_create_timer(TopicTimer.types[:open], 10.hours.from_now)

          # manually open the topic. it should re open 3 days from now, NOT
          # 3 days from creation
          TopicStatusUpdater.new(topic, admin).update!("closed", false)

          timer = TopicTimer.find_by(topic: topic)
          expect(timer).not_to eq(nil)
          expect(timer.duration_minutes).to eq(72 * 60)
          expect(timer.execute_at).to be_within_one_second_of(72.hours.from_now)
        end
      end
    end
  end

  describe "repeat actions" do
    shared_examples "an action that doesn't repeat" do
      it "does not perform the update twice" do
        topic = Fabricate(:topic, status_name => false)
        updated = TopicStatusUpdater.new(topic, admin).update!(status_name, true)
        expect(updated).to eq(true)
        expect(topic.public_send("#{status_name}?")).to eq(true)

        updated = TopicStatusUpdater.new(topic, admin).update!(status_name, true)
        expect(updated).to eq(false)
        expect(topic.posts.where(post_type: Post.types[:small_action]).count).to eq(1)

        updated = TopicStatusUpdater.new(topic, admin).update!(status_name, false)
        expect(updated).to eq(true)
        expect(topic.public_send("#{status_name}?")).to eq(false)

        updated = TopicStatusUpdater.new(topic, admin).update!(status_name, false)
        expect(updated).to eq(false)
        expect(topic.posts.where(post_type: Post.types[:small_action]).count).to eq(2)
      end
    end

    it_behaves_like "an action that doesn't repeat" do
      let(:status_name) { "closed" }
    end

    it_behaves_like "an action that doesn't repeat" do
      let(:status_name) { "visible" }
    end

    it_behaves_like "an action that doesn't repeat" do
      let(:status_name) { "archived" }
    end

    it "updates autoclosed" do
      topic = Fabricate(:topic)
      updated = TopicStatusUpdater.new(topic, admin).update!("autoclosed", true)
      expect(updated).to eq(true)
      expect(topic.closed?).to eq(true)

      updated = TopicStatusUpdater.new(topic, admin).update!("autoclosed", true)
      expect(updated).to eq(false)
      expect(topic.posts.where(post_type: Post.types[:small_action]).count).to eq(1)

      updated = TopicStatusUpdater.new(topic, admin).update!("autoclosed", false)
      expect(updated).to eq(true)
      expect(topic.closed?).to eq(false)

      updated = TopicStatusUpdater.new(topic, admin).update!("autoclosed", false)
      expect(updated).to eq(false)
      expect(topic.posts.where(post_type: Post.types[:small_action]).count).to eq(2)
    end

    it "sets visibility_reason_id" do
      topic = Fabricate(:topic)

      updated = TopicStatusUpdater.new(topic, admin).update!("visible", false)
      expect(updated).to eq(true)
      expect(topic.visible).to eq(false)
      expect(topic.visibility_reason_id).to eq(Topic.visibility_reasons[:unknown])

      updated =
        TopicStatusUpdater.new(topic, admin).update!(
          "visible",
          true,
          { visibility_reason_id: Topic.visibility_reasons[:manually_relisted] },
        )
      expect(updated).to eq(true)
      expect(topic.visible).to eq(true)
      expect(topic.visibility_reason_id).to eq(Topic.visibility_reasons[:manually_relisted])
    end

    it "deletes hot score when topic is unlisted" do
      topic = Fabricate(:topic)
      TopicHotScore.create!(topic_id: topic.id, score: 1.0)

      TopicStatusUpdater.new(topic, admin).update!("visible", false)

      expect(TopicHotScore.find_by(topic_id: topic.id)).to be_nil
    end
  end

  describe "relisting a topic" do
    fab!(:first_post, :post)
    fab!(:topic) { first_post.topic }
    fab!(:topic_localization) { Fabricate(:topic_localization, topic: topic) }

    before do
      topic.update_columns(visible: false, excerpt: "A cached excerpt")
      topic_localization.update_columns(excerpt: "A cached localized excerpt")
    end

    it "clears cached excerpts when the first post is hidden" do
      first_post.update_columns(hidden: true)

      described_class.new(topic, admin).update!("visible", true)

      expect(topic.reload.excerpt).to be_nil
      expect(topic_localization.reload.excerpt).to be_nil
    end

    it "keeps cached excerpts when the first post is visible" do
      described_class.new(topic, admin).update!("visible", true)

      expect(topic.reload.excerpt).to eq("A cached excerpt")
      expect(topic_localization.reload.excerpt).to eq("A cached localized excerpt")
    end
  end

  describe "tracking state notifications on visibility change" do
    before { SiteSetting.experimental_topic_category_change_notification = true }

    it "publishes delete when topic becomes invisible" do
      topic = Fabricate(:topic)

      messages =
        MessageBus.track_publish("/delete") do
          TopicStatusUpdater.new(topic, admin).update!("visible", false)
        end

      expect(messages.length).to eq(1)
      expect(messages.first.data["topic_id"]).to eq(topic.id)
      expect(messages.first.data["message_type"]).to eq(TopicTrackingState::DELETE_MESSAGE_TYPE)
    end

    it "publishes recover when topic becomes visible again" do
      topic = Fabricate(:topic, visible: false)

      messages =
        MessageBus.track_publish("/recover") do
          TopicStatusUpdater.new(topic, admin).update!("visible", true)
        end

      expect(messages.length).to eq(1)
      expect(messages.first.data["topic_id"]).to eq(topic.id)
      expect(messages.first.data["message_type"]).to eq(TopicTrackingState::RECOVER_MESSAGE_TYPE)
    end

    it "does not publish for non-regular topics" do
      topic = Fabricate(:private_message_topic)

      messages =
        MessageBus.track_publish("/delete") do
          TopicStatusUpdater.new(topic, admin).update!("visible", false)
        end

      expect(messages.length).to eq(0)
    end
  end
end
