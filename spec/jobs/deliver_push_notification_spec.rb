# frozen_string_literal: true

RSpec.describe Jobs::DeliverPushNotification do
  fab!(:user)
  fab!(:post)

  let(:payload) do
    {
      "notification_type" => 1,
      "post_url" => "/t/#{post.topic_id}/#{post.post_number}",
      "excerpt" => "Hello you",
    }
  end

  before do
    freeze_time
    SiteSetting.push_notification_time_window_mins = 5
  end

  describe "time window gate" do
    fab!(:time_window_push_subscription) { Fabricate(:bound_push_subscription, user: user) }

    it "does not deliver when user is missing" do
      PushNotificationPusher.expects(:push).never
      HubPushNotificationPusher.expects(:push).never
      Jobs::DeliverPushNotification.new.execute(user_id: -999, payload: payload)
    end

    it "does not deliver when user was recently seen" do
      user.update!(last_seen_at: 1.minute.ago)
      PushNotificationPusher.expects(:push).never
      HubPushNotificationPusher.expects(:push).never
      Jobs::DeliverPushNotification.new.execute(user_id: user.id, payload: payload)
    end

    it "delivers when user is offline" do
      user.update!(last_seen_at: 10.minutes.ago)
      PushNotificationPusher.expects(:push).with(user, payload)
      HubPushNotificationPusher.expects(:push).with(user, payload)
      Jobs::DeliverPushNotification.new.execute(user_id: user.id, payload: payload)
    end

    it "delivers when bypass_time_window is true despite user being active" do
      user.update!(last_seen_at: 1.minute.ago)
      PushNotificationPusher.expects(:push).with(user, payload)
      HubPushNotificationPusher.expects(:push).with(user, payload)

      Jobs::DeliverPushNotification.new.execute(
        user_id: user.id,
        bypass_time_window: true,
        payload: payload,
      )
    end
  end

  describe "pushes delayed for an active user" do
    let(:alert_payload) do
      payload.merge(
        "topic_id" => post.topic_id,
        "post_id" => post.id,
        "post_number" => post.post_number,
      )
    end

    before do
      Fabricate(:bound_push_subscription, user:)
      user.update!(last_seen_at: 1.minute.ago)
    end

    def schedule_push
      PostAlerter.push_notification(user, alert_payload)
      user.update!(last_seen_at: 1.hour.ago)
      described_class.jobs.last["args"].first.symbolize_keys
    end

    def read_post
      PostTiming.process_timings(user, post.topic_id, 1000, [[post.post_number, 1000]])
    end

    it "sends an unread push even if the user is still active after the wait" do
      args = schedule_push
      user.update!(last_seen_at: Time.zone.now)

      PushNotificationPusher.expects(:push).once
      described_class.new.execute(args)
    end

    context "when scheduling the wait" do
      let(:last_seen_at) { Time.zone.now }

      before do
        SiteSetting.push_notification_time_window_mins = 1
        SiteSetting.active_user_rate_limit_secs = 60
        user.update!(last_seen_at:)
      end

      def due_after(elapsed)
        freeze_time(last_seen_at + elapsed)
        PostAlerter.push_notification(user, alert_payload)
        job = described_class.jobs.last
        (job["at"] || Time.zone.now.to_f) - last_seen_at.to_f
      end

      it "leaves an active user the whole window to read, however old their recorded activity is" do
        expect(due_after(55.seconds)).to eq(120)
      end

      it "never schedules a push before an earlier one" do
        due = [5, 55, 65, 115, 125].map { |elapsed| due_after(elapsed.seconds) }

        expect(due).to eq([120, 120, 120, 120, 125])
      end

      it "keeps the shorter wait for pushes that can't become read" do
        freeze_time(last_seen_at + 55.seconds)

        expect_enqueued_with(job: :deliver_push_notification, at: 5.seconds.from_now) do
          PostAlerter.push_notification(user, payload)
        end
      end

      it "sends right away when the user was never seen" do
        user.update!(last_seen_at: nil)
        PostAlerter.push_notification(user, alert_payload)

        expect(described_class.jobs.last["at"]).to be_nil
      end

      it "sends right away when the wait is disabled" do
        SiteSetting.push_notification_time_window_mins = 0

        expect(due_after(5.seconds)).to eq(5)
      end
    end

    it "keeps an unread mention when the user skips to a later post" do
      notice = PostAlerter.new.create_notification(user, Notification.types[:mentioned], post)
      args = described_class.jobs.last["args"].first.symbolize_keys
      later = Fabricate(:post, topic: post.topic)
      PostTiming.process_timings(user, post.topic_id, 1000, [[later.post_number, 1000]])

      expect(notice.reload.read).to eq(false)
      PushNotificationPusher.expects(:push).once
      described_class.new.execute(args)
    end

    it "cancels the mention when the user reads its post" do
      PostAlerter.new.create_notification(user, Notification.types[:mentioned], post)
      args = described_class.jobs.last["args"].first.symbolize_keys
      read_post

      PushNotificationPusher.expects(:push).never
      described_class.new.execute(args)
    end

    it "honors dismissal of a new mention on a previously read post" do
      read_post
      post.revise(post.user, raw: "Added a mention for @#{user.username}")
      Jobs::PostAlert.new.execute(Jobs::PostAlert.jobs.last["args"].first.symbolize_keys)
      notice = user.notifications.find_by!(notification_type: Notification.types[:mentioned])
      args = described_class.jobs.last["args"].first.symbolize_keys

      PushNotificationPusher.expects(:push).once
      described_class.new.execute(args)
      Notification.read(user, [notice.id])
      described_class.new.execute(args)
    end

    it "cancels a mention when a nested topic visit marks hidden replies read" do
      SiteSetting.nested_replies_enabled = true
      SiteSetting.nested_replies_default = true
      reply = Fabricate(:post, topic: post.topic)
      PostAlerter.new.create_notification(user, Notification.types[:mentioned], reply)
      args = described_class.jobs.last["args"].first.symbolize_keys
      NestedTopicsController.defer_mark_caught_up(post.topic_id, user.id)
      Scheduler::Defer.do_all_work

      expect(reply.seen?(user)).to eq(false)
      PushNotificationPusher.expects(:push).never
      described_class.new.execute(args)
    end

    it "still honors bulk dismissal of watched topic posts" do
      read_post
      reply = Fabricate(:post, topic: post.topic)
      PostAlerter.new.create_notification(user, Notification.types[:posted], reply)
      args = described_class.jobs.last["args"].first.symbolize_keys
      TopicsBulkAction.new(user, [post.topic_id], type: "dismiss_posts").perform!
      user.update!(last_seen_at: 1.hour.ago)

      PushNotificationPusher.expects(:push).never
      described_class.new.execute(args)
    end

    it "skips a post that was read during the wait" do
      args = schedule_push
      read_post

      PushNotificationPusher.expects(:push).never
      described_class.new.execute(args)
    end

    it "sends a push about a post that was already read before it, like a reminder" do
      read_post
      args = schedule_push

      PushNotificationPusher.expects(:push).once
      described_class.new.execute(args)
    end

    it "still drops pushes that can't become read, like an invite, if the user stays active" do
      PostAlerter.push_notification(user, payload)
      args = described_class.jobs.last["args"].first.symbolize_keys
      user.update!(last_seen_at: Time.zone.now)

      PushNotificationPusher.expects(:push).never
      described_class.new.execute(args)
    end

    it "skips a post the user can no longer see" do
      args = schedule_push
      post.topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))

      PushNotificationPusher.expects(:push).never
      described_class.new.execute(args)
    end

    it "respects admin notification suppression when a topic moves to a private category" do
      SiteSetting.suppress_secured_categories_from_admin = true
      user.update!(admin: true)
      args = schedule_push
      post.topic.update!(category: Fabricate(:private_category, group: Fabricate(:group)))

      expect(user.guardian.can_see?(post.reload)).to eq(true)
      PushNotificationPusher.expects(:push).never
      described_class.new.execute(args)
    end

    it "skips a post deleted by a moderator or its author" do
      args = schedule_push
      PushNotificationPusher.expects(:push).never

      post.update!(user_deleted: true)
      described_class.new.execute(args)

      post.update!(user_deleted: false)
      post.trash!
      described_class.new.execute(args)
    end

    it "skips users who were suspended or turned on do not disturb" do
      args = schedule_push
      PushNotificationPusher.expects(:push).never

      timing =
        Fabricate(:do_not_disturb_timing, user:, starts_at: 1.minute.ago, ends_at: 1.hour.from_now)
      described_class.new.execute(args)

      timing.destroy!
      user.update!(suspended_at: Time.zone.now, suspended_till: 1.year.from_now)
      described_class.new.execute(args)
    end
  end

  describe "web push delivery" do
    before { user.update!(last_seen_at: 10.minutes.ago) }

    it "calls PushNotificationPusher when user has push subscriptions" do
      Fabricate(:bound_push_subscription, user: user)
      PushNotificationPusher.expects(:push).with(user, payload).once
      Jobs::DeliverPushNotification.new.execute(user_id: user.id, payload: payload)
    end

    it "does not call PushNotificationPusher when user has no push subscriptions" do
      PushNotificationPusher.expects(:push).never
      Jobs::DeliverPushNotification.new.execute(user_id: user.id, payload: payload)
    end
  end

  describe "hub push delivery" do
    before { user.update!(last_seen_at: 10.minutes.ago) }

    it "calls HubPushNotificationPusher" do
      HubPushNotificationPusher.expects(:push).with(user, payload).once
      Jobs::DeliverPushNotification.new.execute(user_id: user.id, payload: payload)
    end
  end

  describe "both mechanisms" do
    it "delivers via both pushers for the same user" do
      user.update!(last_seen_at: 10.minutes.ago)
      Fabricate(:bound_push_subscription, user: user)

      PushNotificationPusher.expects(:push).with(user, payload).once
      HubPushNotificationPusher.expects(:push).with(user, payload).once

      Jobs::DeliverPushNotification.new.execute(user_id: user.id, payload: payload)
    end

    it "does not deliver to a deactivated user" do
      Fabricate(:bound_push_subscription, user: user)
      user.update!(active: false, last_seen_at: 10.minutes.ago)

      PushNotificationPusher.expects(:push).never
      HubPushNotificationPusher.expects(:push).never

      Jobs::DeliverPushNotification.new.execute(user_id: user.id, payload: payload)
    end
  end

  describe "content localization" do
    fab!(:topic) { Fabricate(:topic, title: "Original topic title", locale: "en") }
    fab!(:localized_post) do
      Fabricate(:post, topic: topic, raw: "Original post content", locale: "en")
    end

    let(:localizable_payload) do
      {
        "notification_type" => 1,
        "post_url" => "/t/#{topic.id}/#{localized_post.post_number}",
        "topic_title" => topic.title,
        "topic_id" => topic.id,
        "post_id" => localized_post.id,
        "excerpt" => "Original post content",
        "username" => "system",
        "post_number" => localized_post.post_number,
      }
    end

    before do
      SiteSetting.content_localization_enabled = true
      SiteSetting.allowed_user_locales = "all"
      user.update!(last_seen_at: 10.minutes.ago, locale: "ja")
    end

    it "localizes payload before delivering to web push" do
      Fabricate(:bound_push_subscription, user: user)
      Fabricate(
        :topic_localization,
        topic: topic,
        locale: "ja",
        title: "ローカライズされたトピック",
        fancy_title: "ローカライズされたトピック",
      )
      Fabricate(
        :post_localization,
        post: localized_post,
        locale: "ja",
        raw: "ローカライズされた投稿",
        cooked: "<p>ローカライズされた投稿</p>",
      )

      PushNotificationPusher
        .expects(:push)
        .with { |u, p| p[:topic_title] == "ローカライズされたトピック" && p[:excerpt] == "ローカライズされた投稿" }
        .once

      Jobs::DeliverPushNotification.new.execute(user_id: user.id, payload: localizable_payload)
    end

    it "localizes payload before delivering to hub push" do
      SiteSetting.allowed_user_api_push_urls = "https://hub.example.com/push"
      client = Fabricate(:user_api_key_client)
      Fabricate(
        :user_api_key,
        user: user,
        scopes: ["notifications"].map { |name| UserApiKeyScope.new(name: name) },
        push_url: "https://hub.example.com/push",
        user_api_key_client_id: client.id,
      )
      Fabricate(
        :topic_localization,
        topic: topic,
        locale: "ja",
        title: "ローカライズされたトピック",
        fancy_title: "ローカライズされたトピック",
      )

      body = nil
      stub_request(:post, "https://hub.example.com/push").to_return do |request|
        body = JSON.parse(request.body)
        { status: 200 }
      end

      Jobs::DeliverPushNotification.new.execute(user_id: user.id, payload: localizable_payload)

      expect(body["notifications"].first["topic_title"]).to eq("ローカライズされたトピック")
    end

    it "does not localize when content_localization_enabled is false" do
      SiteSetting.content_localization_enabled = false
      Fabricate(:bound_push_subscription, user: user)
      Fabricate(
        :topic_localization,
        topic: topic,
        locale: "ja",
        title: "ローカライズされたトピック",
        fancy_title: "ローカライズされたトピック",
      )

      PushNotificationPusher
        .expects(:push)
        .with do |u, p|
          p[:topic_title] == "Original topic title" || p["topic_title"] == "Original topic title"
        end
        .once

      Jobs::DeliverPushNotification.new.execute(user_id: user.id, payload: localizable_payload)
    end

    it "keeps the original excerpt when the translation is for an older version of the post" do
      Fabricate(:bound_push_subscription, user: user)
      Fabricate(
        :post_localization,
        post: localized_post,
        locale: "ja",
        post_version: localized_post.version - 1,
        cooked: "<p>古い翻訳</p>",
      )

      PushNotificationPusher.expects(:push).with { |_, p| p[:excerpt] == "Original post content" }

      Jobs::DeliverPushNotification.new.execute(user_id: user.id, payload: localizable_payload)
    end

    it "keeps the original content when the user turned off automatic translation" do
      user.user_option.update!(automatically_translate: false)
      Fabricate(:bound_push_subscription, user: user)
      Fabricate(:post_localization, post: localized_post, locale: "ja", cooked: "<p>翻訳</p>")

      PushNotificationPusher.expects(:push).with { |_, p| p[:excerpt] == "Original post content" }

      Jobs::DeliverPushNotification.new.execute(user_id: user.id, payload: localizable_payload)
    end

    it "keeps a caller-provided excerpt" do
      Fabricate(:bound_push_subscription, user: user)
      Fabricate(:topic_localization, topic: topic, locale: "ja", title: "ローカライズされたトピック")
      Fabricate(:post_localization, post: localized_post, locale: "ja", cooked: "<p>翻訳</p>")

      PushNotificationPusher
        .expects(:push)
        .with do |_, p|
          p[:topic_title] == "ローカライズされたトピック" && p[:excerpt] == "Original post content"
        end

      Jobs::DeliverPushNotification.new.execute(
        user_id: user.id,
        payload: localizable_payload,
        keep_excerpt: true,
      )
    end

    describe "when a translation is still pending" do
      let(:plugin) { Plugin::Instance.new }
      let(:pending) { [true] }
      let(:pending_modifier) { Proc.new { |_pending, _post, _user| pending.first } }

      before do
        Fabricate(:bound_push_subscription, user: user)
        DiscoursePluginRegistry.register_modifier(
          plugin,
          :deliver_push_notification_localization_pending,
          &pending_modifier
        )
      end

      after do
        DiscoursePluginRegistry.unregister_modifier(
          plugin,
          :deliver_push_notification_localization_pending,
          &pending_modifier
        )
      end

      def deliver(**args)
        Jobs::DeliverPushNotification.new.execute(
          user_id: user.id,
          payload: localizable_payload,
          **args,
        )
      end

      def held_token
        Jobs::DeliverPushNotification.jobs.last.dig("args", 0, "localization_wait_token")
      end

      it "holds the push until the wait limit at most" do
        SiteSetting.push_notification_localization_max_wait_mins = 3
        PushNotificationPusher.expects(:push).never

        expect_enqueued_with(job: :deliver_push_notification, at: 3.minutes.from_now) { deliver }
        expect(held_token).to be_present
      end

      it "sends the held push once it is released by a stored translation" do
        PushNotificationPusher.expects(:push).with { |_, p| p[:excerpt] == "ローカライズされた投稿" }.once

        deliver
        token = held_token
        Jobs::DeliverPushNotification.jobs.clear

        pending[0] = false
        Fabricate(
          :post_localization,
          post: localized_post,
          locale: "ja",
          cooked: "<p>ローカライズされた投稿</p>",
        )

        released = Jobs::DeliverPushNotification.jobs.map { |job| job["args"].first }
        expect(released.map { |a| a["localization_wait_token"] }).to eq([token])

        # The release and the wait limit both deliver the held push; only one sends it.
        2.times { deliver(localization_wait_token: token) }
      end

      it "still sends a held push whose wait state has expired" do
        deliver
        token = held_token
        Discourse.redis.del("push_notification_localization_wait:#{localized_post.id}")

        PushNotificationPusher.expects(:push).once

        deliver(localization_wait_token: token)
      end

      it "lets another delivery send a held push when one fails" do
        deliver
        token = held_token

        PushNotificationPusher.stubs(:push).raises(StandardError).then.returns(nil)

        expect { deliver(localization_wait_token: token) }.to raise_error(StandardError)

        PushNotificationPusher.expects(:push).once
        deliver(localization_wait_token: token)
      end

      it "sends the held push at the wait limit even when the translation never came" do
        deliver
        token = held_token

        PushNotificationPusher.expects(:push).with { |_, p| p[:excerpt] == "Original post content" }

        deliver(localization_wait_token: token)
      end

      it "does not leave a held push behind for its retry to duplicate when holding fails" do
        Post.any_instance.stubs(:reload).raises(ActiveRecord::ConnectionNotEstablished)
        PushNotificationPusher.expects(:push).never

        expect { deliver }.to raise_error(ActiveRecord::ConnectionNotEstablished)

        deliver(localization_wait_token: held_token)
      end

      it "does not release pushes held for other locales" do
        deliver
        Jobs::DeliverPushNotification.jobs.clear

        Fabricate(:post_localization, post: localized_post, locale: "de")

        expect(Jobs::DeliverPushNotification.jobs).to be_empty
      end

      it "releases every held push when the translator is done with the post" do
        deliver
        token = held_token
        Jobs::DeliverPushNotification.jobs.clear

        DiscourseEvent.trigger(:post_localizations_finished, localized_post.id)

        released = Jobs::DeliverPushNotification.jobs.map { |job| job["args"].first }
        expect(released.map { |a| a["localization_wait_token"] }).to eq([token])
      end

      it "does not hold the push once the translator is done with the post" do
        PushNotificationLocalizationWait.finish(localized_post.id)
        PushNotificationPusher.expects(:push).once

        expect_not_enqueued_with(job: :deliver_push_notification) { deliver }
      end

      it "sends right away when the translation was stored while holding the push" do
        PushNotificationLocalizationWait
          .stubs(:hold)
          .with do
            pending[0] = false
            true
          end
          .returns("token")
        PushNotificationLocalizationWait
          .expects(:claim)
          .with(localized_post.id, "token")
          .returns(true)
        PushNotificationPusher.expects(:push).once

        deliver
      end

      it "does not wait when the wait limit is 0" do
        SiteSetting.push_notification_localization_max_wait_mins = 0
        PushNotificationPusher.expects(:push).once

        expect_not_enqueued_with(job: :deliver_push_notification) { deliver }
      end

      it "does not wait when the user understands the language of the post" do
        user.user_option.update!(understood_languages: ["en"])
        PushNotificationPusher.expects(:push).once

        expect_not_enqueued_with(job: :deliver_push_notification) { deliver }
      end
    end
  end
end
