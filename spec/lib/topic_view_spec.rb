# frozen_string_literal: true

require "topic_view"

RSpec.describe TopicView do
  fab!(:user) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:moderator)
  fab!(:admin)
  fab!(:topic)
  fab!(:evil_trout)
  fab!(:first_poster) { topic.user }
  fab!(:anonymous)

  let(:topic_view) { TopicView.new(topic.id, evil_trout) }

  describe "preload" do
    it "allows preloading of data" do
      preloaded_topic_view = nil
      preloader = lambda { |view| preloaded_topic_view = view }

      TopicView.on_preload(&preloader)

      expect(preloaded_topic_view).to eq(nil)
      topic_view
      expect(preloaded_topic_view).to eq(topic_view)

      TopicView.cancel_preload(&preloader)
    end
  end

  describe "#has_localized_content?" do
    before { SiteSetting.content_localization_enabled = true }

    it "ignores localizations on posts that are not eligible for translation" do
      localized_topic = Fabricate(:topic, locale: "en")
      post = Fabricate(:post, topic: localized_topic, locale: nil)
      Fabricate(:post_localization, post:, locale: "en")

      expect(TopicView.new(localized_topic.id, user).has_localized_content?).to eq(false)
    end

    it "detects a site-default post localization when default fallback is enabled" do
      SiteSetting.default_locale = "en"
      SiteSetting.content_localization_use_default_locale_when_unsupported = true
      localized_topic = Fabricate(:topic, locale: "de")
      post = Fabricate(:post, topic: localized_topic, locale: "ja")
      Fabricate(:post_localization, post:, locale: "en")

      I18n.with_locale(:de) do
        expect(TopicView.new(localized_topic.id, user).has_localized_content?).to eq(true)
      end
    end
  end

  describe "#reset_post_collection" do
    fab!(:post1) { Fabricate(:post, topic: topic) }
    fab!(:post2) { Fabricate(:post, topic: topic) }
    fab!(:post3) { Fabricate(:post, topic: topic) }

    it "replaces the posts collection" do
      tv = TopicView.new(topic.id, evil_trout)
      original_posts = tv.posts.to_a

      new_posts = [post3]
      tv.reset_post_collection(posts: new_posts)

      expect(tv.posts).to eq(new_posts)
      expect(tv.posts).not_to eq(original_posts)
    end

    it "clears memoized state derived from the previous posts" do
      tv = TopicView.new(topic.id, evil_trout)

      tv.all_post_actions
      tv.reviewable_counts
      tv.mentioned_users
      tv.category_group_moderator_user_ids
      tv.primary_group_names
      tv.last_post

      tv.reset_post_collection(posts: [post2])

      expect(tv.all_post_actions).to be_a(Hash)
      expect(tv.last_post).to eq(post2)
      expect(tv.mentioned_users).to eq({})
      expect(tv.primary_group_names).to be_a(Hash)
    end

    it "allows preload hooks to run on the new posts" do
      tv = TopicView.new(topic.id, evil_trout)
      preloaded_post_ids = nil
      preloader = lambda { |view| preloaded_post_ids = view.posts.map(&:id) }

      TopicView.on_preload(&preloader)

      tv.reset_post_collection(posts: [post2, post3])
      TopicView.preload(tv)

      expect(preloaded_post_ids).to contain_exactly(post2.id, post3.id)
    ensure
      TopicView.cancel_preload(&preloader)
    end

    it "skips post loading when skip_post_loading is true" do
      tv = TopicView.new(topic.id, evil_trout, skip_post_loading: true)

      expect(tv.page).to eq(1)
      expect(tv.posts).to eq([])
      expect(tv.filtered_posts.count).to eq(0)
      expect(tv.topic).to eq(topic)

      tv.reset_post_collection(posts: [post1, post2])
      expect(tv.posts).to eq([post1, post2])
    end

    it "does not count posts to work out the page when skip_post_loading is true" do
      queries =
        track_sql_queries do
          TopicView.new(topic.id, evil_trout, skip_post_loading: true, post_number: 3)
        end

      expect(queries.grep(/SELECT COUNT\(\*\) FROM "posts"/)).to be_empty
    end

    it "skips post loading for skip_post_loading_if_nested only when topic is nested" do
      SiteSetting.nested_replies_enabled = true

      flat_tv = TopicView.new(topic.id, evil_trout, skip_post_loading_if_nested: true)
      expect(flat_tv.skip_post_loading).to be_falsey
      expect(flat_tv.posts).to eq([post1, post2, post3])

      Fabricate(:nested_topic, topic: topic)
      nested_tv = TopicView.new(topic.id, evil_trout, skip_post_loading_if_nested: true)
      expect(nested_tv.skip_post_loading).to eq(true)
      expect(nested_tv.posts).to eq([])
    end
  end

  describe "#reset_post_collection (memoize_for_posts)" do
    fab!(:post1) { Fabricate(:post, topic: topic) }
    fab!(:post2) { Fabricate(:post, topic: topic) }

    it "clears all registered post-dependent caches when posts are replaced" do
      tv = TopicView.new(topic.id, evil_trout)

      # Force memoization of a registered cache
      tv.all_post_actions
      expect(tv.instance_variable_defined?(:@all_post_actions)).to eq(true)

      tv.reset_post_collection(posts: [post1])

      expect(tv.instance_variable_defined?(:@all_post_actions)).to eq(false)
    end

    it "clears caches with custom ivar names" do
      tv = TopicView.new(topic.id, evil_trout)

      # primary_group_names is registered as `memoize_for_posts :primary_group_names, :@group_names`
      tv.primary_group_names
      expect(tv.instance_variable_defined?(:@group_names)).to eq(true)

      tv.reset_post_collection(posts: [post1])

      expect(tv.instance_variable_defined?(:@group_names)).to eq(false)
    end

    it "allows plugins to register their own post-dependent caches" do
      original_ivars = TopicView.post_dependent_ivars.dup
      TopicView.memoize_for_posts(:test_plugin_cache)

      tv = TopicView.new(topic.id, evil_trout)
      tv.instance_variable_set(:@test_plugin_cache, { some: "data" })

      tv.reset_post_collection(posts: [post1])

      expect(tv.instance_variable_defined?(:@test_plugin_cache)).to eq(false)
    ensure
      TopicView.post_dependent_ivars = original_ivars
    end

    it "replaces @posts with the new collection" do
      tv = TopicView.new(topic.id, evil_trout)

      tv.reset_post_collection(posts: [post2])
      expect(tv.posts).to eq([post2])

      tv.reset_post_collection(posts: [post1, post2])
      expect(tv.posts).to eq([post1, post2])
    end
  end

  it "raises a not found error if the topic doesn't exist" do
    expect { TopicView.new(1_231_232, evil_trout) }.to raise_error(Discourse::NotFound)
  end

  it "accepts a topic or a topic id" do
    expect(TopicView.new(topic, evil_trout).topic).to eq(topic)
    expect(TopicView.new(topic.id, evil_trout).topic).to eq(topic)
  end

  # see also spec/controllers/topics_controller_spec.rb TopicsController::show::permission errors
  it "raises an error if the user can't see the topic" do
    Guardian.any_instance.expects(:can_see?).with(topic).returns(false)
    expect { topic_view }.to raise_error(Discourse::InvalidAccess)
  end

  it "handles deleted topics" do
    topic.trash!(admin)
    expect { TopicView.new(topic.id, user) }.to raise_error(Discourse::InvalidAccess)
    expect { TopicView.new(topic.id, admin) }.not_to raise_error
  end

  describe "filter options" do
    fab!(:p0) { Fabricate(:post, topic: topic) }
    fab!(:p1) { Fabricate(:post, topic: topic, post_type: Post.types[:moderator_action]) }
    fab!(:p2) { Fabricate(:post, topic: topic, post_type: Post.types[:small_action]) }

    it "omits moderator actions and small posts when only_regular is set" do
      tv = TopicView.new(topic.id, nil)
      expect(tv.filtered_post_ids).to eq([p0.id, p1.id, p2.id])

      tv = TopicView.new(topic.id, nil, only_regular: true)
      expect(tv.filtered_post_ids).to eq([p0.id])
    end

    it "omits the first post when exclude_first is set" do
      tv = TopicView.new(topic.id, nil, exclude_first: true)
      expect(tv.filtered_post_ids).to eq([p0.id, p1.id, p2.id])
    end
  end

  describe "custom filters" do
    fab!(:p0) { Fabricate(:post, topic: topic) }
    fab!(:p1) { Fabricate(:post, topic: topic, wiki: true) }

    let(:tv) { described_class.new(topic.id, evil_trout, { filter: }) }
    let(:enabled?) { true }
    let(:filter) { "wiki" }

    before do
      described_class.add_custom_filter("wiki", enabled: method(:enabled?)) do |posts, topic_view|
        posts.where(wiki: true)
      end
    end

    after { described_class.custom_filters.clear }

    it "applies custom filters" do
      expect(tv.filter_posts).to contain_exactly(p1)
    end

    context "when the custom filter is disabled" do
      let(:enabled?) { false }

      it "does not apply the custom filter" do
        expect(tv.filter_posts).to contain_exactly(p0, p1)
      end
    end
  end

  describe "setup_filtered_posts" do
    describe "filters posts with ignored users" do
      fab!(:ignored_user) { Fabricate(:ignored_user, user: evil_trout, ignored_user: user) }
      let!(:post) { Fabricate(:post, topic: topic, user: first_poster) }
      let!(:post2) { Fabricate(:post, topic: topic, user: evil_trout) }
      let!(:post3) { Fabricate(:post, topic: topic, user: user) }

      it "filters out ignored user posts" do
        tv = TopicView.new(topic.id, evil_trout)
        expect(tv.filtered_post_ids).to eq([post.id, post2.id])
      end

      it "returns nil for next_page" do
        tv = TopicView.new(topic.id, evil_trout)
        expect(tv.next_page).to eq(nil)
      end

      context "when an ignored user made the original post" do
        let!(:post) { Fabricate(:post, topic: topic, user: user) }

        it "filters out ignored user posts only" do
          tv = TopicView.new(topic.id, evil_trout)
          expect(tv.filtered_post_ids).to eq([post.id, post2.id])
        end
      end

      context "when an anonymous user made a post" do
        let!(:post4) { Fabricate(:post, topic: topic, user: anonymous) }

        it "filters out ignored user posts only" do
          tv = TopicView.new(topic.id, evil_trout)
          expect(tv.filtered_post_ids).to eq([post.id, post2.id, post4.id])
        end
      end

      context "when an anonymous (non signed-in) user is viewing a Topic" do
        let!(:post4) { Fabricate(:post, topic: topic, user: anonymous) }

        it "filters out ignored user posts only" do
          tv = TopicView.new(topic.id, nil)
          expect(tv.filtered_post_ids).to eq([post.id, post2.id, post3.id, post4.id])
        end
      end

      context "when a staff user is ignored" do
        let!(:admin) { Fabricate(:user, admin: true) }
        let!(:admin_ignored_user) do
          Fabricate(:ignored_user, user: evil_trout, ignored_user: admin)
        end
        let!(:post4) { Fabricate(:post, topic: topic, user: admin) }

        it "filters out ignored user excluding the staff user" do
          tv = TopicView.new(topic.id, evil_trout)
          expect(tv.filtered_post_ids).to eq([post.id, post2.id, post4.id])
        end
      end
    end
  end

  describe "chunk_size" do
    it "returns `chunk_size` by default" do
      expect(TopicView.new(topic.id, evil_trout).chunk_size).to eq(TopicView.chunk_size)
    end

    it "returns `print_chunk_size` when print param is true" do
      tv = TopicView.new(topic.id, evil_trout, print: true)
      expect(tv.chunk_size).to eq(TopicView.print_chunk_size)
    end
  end

  context "with a few sample posts" do
    fab!(:p1) { Fabricate(:post, topic: topic, user: first_poster, percent_rank: 1) }
    fab!(:p2) { Fabricate(:post, topic: topic, user: evil_trout, percent_rank: 0.5) }
    fab!(:p3) { Fabricate(:post, topic: topic, user: first_poster, percent_rank: 0) }

    it "finds the best responses" do
      best2 = TopicView.new(topic.id, evil_trout, best: 2)
      expect(best2.posts.count).to eq(2)
      expect(best2.posts[0].id).to eq(p2.id)
      expect(best2.posts[1].id).to eq(p3.id)

      topic.update_status("closed", true, admin)
      expect(topic.posts.count).to eq(4)

      # should not get the status post
      best = TopicView.new(topic.id, nil, best: 99)
      expect(best.posts.count).to eq(2)
      expect(best.filtered_post_ids.size).to eq(3)
      expect(best.posts.pluck(:id)).to match_array([p2.id, p3.id])

      # should get no results for trust level too low
      best = TopicView.new(topic.id, nil, best: 99, min_trust_level: evil_trout.trust_level + 1)
      expect(best.posts.count).to eq(0)

      # should filter out the posts with a score that is too low
      best = TopicView.new(topic.id, nil, best: 99, min_score: 99)
      expect(best.posts.count).to eq(0)

      # should filter out everything if min replies not met
      best = TopicView.new(topic.id, nil, best: 99, min_replies: 99)
      expect(best.posts.count).to eq(0)

      # should punch through posts if the score is high enough
      p2.update_column(:score, 100)

      best =
        TopicView.new(
          topic.id,
          nil,
          best: 99,
          bypass_trust_level_score: 100,
          min_trust_level: evil_trout.trust_level + 1,
        )
      expect(best.posts.count).to eq(1)

      # 0 means ignore
      best =
        TopicView.new(
          topic.id,
          nil,
          best: 99,
          bypass_trust_level_score: 0,
          min_trust_level: evil_trout.trust_level + 1,
        )
      expect(best.posts.count).to eq(0)

      # If we restrict to posts a moderator liked, return none
      best = TopicView.new(topic.id, nil, best: 99, only_moderator_liked: true)
      expect(best.posts.count).to eq(0)

      # It doesn't count likes from admins
      PostActionCreator.like(admin, p3)
      best = TopicView.new(topic.id, nil, best: 99, only_moderator_liked: true)
      expect(best.posts.count).to eq(0)

      # It should find the post liked by the moderator
      PostActionCreator.like(moderator, p2)
      best = TopicView.new(topic.id, nil, best: 99, only_moderator_liked: true)
      expect(best.posts.count).to eq(1)
    end

    it "raises NotLoggedIn if the user isn't logged in and is trying to view a private message" do
      Topic.any_instance.expects(:private_message?).returns(true)
      expect { TopicView.new(topic.id, nil) }.to raise_error(Discourse::NotLoggedIn)
    end

    context "when log_check_personal_message is enabled" do
      fab!(:group)
      fab!(:private_message) { Fabricate(:private_message_topic, allowed_groups: [group]) }

      before do
        SiteSetting.log_personal_messages_views = true
        evil_trout.admin = true
      end

      it "logs view if Admin views personal message for other user/group" do
        allowed_user = private_message.topic_allowed_users.first.user
        TopicView.new(private_message.id, allowed_user)
        expect(UserHistory.where(action: UserHistory.actions[:check_personal_message]).count).to eq(
          0,
        )

        TopicView.new(private_message.id, evil_trout)
        expect(UserHistory.where(action: UserHistory.actions[:check_personal_message]).count).to eq(
          1,
        )
      end

      it "does not log personal message view for group he belongs to" do
        group.users << evil_trout
        TopicView.new(private_message.id, evil_trout)
        expect(UserHistory.where(action: UserHistory.actions[:check_personal_message]).count).to eq(
          0,
        )
      end

      it "does not log personal message view for his own personal message" do
        private_message.allowed_users << evil_trout
        TopicView.new(private_message.id, evil_trout)
        expect(UserHistory.where(action: UserHistory.actions[:check_personal_message]).count).to eq(
          0,
        )
      end

      it "does not log personal message view if user can't see the message" do
        expect { TopicView.new(private_message.id, user) }.to raise_error(Discourse::InvalidAccess)
        expect(UserHistory.where(action: UserHistory.actions[:check_personal_message]).count).to eq(
          0,
        )
      end

      it "does not log personal message view if there exists a similar log in previous hour" do
        2.times { TopicView.new(private_message.id, evil_trout) }
        expect(UserHistory.where(action: UserHistory.actions[:check_personal_message]).count).to eq(
          1,
        )

        freeze_time(2.hours.from_now)

        TopicView.new(private_message.id, evil_trout)
        expect(UserHistory.where(action: UserHistory.actions[:check_personal_message]).count).to eq(
          2,
        )
      end
    end

    it "provides an absolute url" do
      expect(topic_view.absolute_url).to eq("http://test.localhost/t/#{topic.slug}/#{topic.id}")
    end

    context "with subfolder" do
      it "provides the correct absolute url" do
        set_subfolder "/forum"
        expect(topic_view.absolute_url).to eq(
          "http://test.localhost/forum/t/#{topic.slug}/#{topic.id}",
        )
      end
    end

    it "provides a summary of the first post" do
      expect(topic_view.summary).to be_present
    end

    describe "#get_canonical_path" do
      fab!(:topic)
      let(:path) { "/1234" }

      before do
        topic.stubs(:relative_url).returns(path)
        TopicView.any_instance.stubs(:find_topic).with(1234).returns(topic)
      end

      it "generates canonical path correctly" do
        expect(TopicView.new(1234, user).canonical_path).to eql(path)
        expect(TopicView.new(1234, user, page: 5).canonical_path).to eql("/1234?page=5")
      end

      it "generates a canonical correctly for paged results" do
        5.times { |i| Fabricate(:post, post_number: i + 1, topic: topic) }

        expect(TopicView.new(1234, user, post_number: 5, limit: 2).canonical_path).to eql(
          "/1234?page=3",
        )
      end

      it "generates canonical path correctly by skipping whisper posts" do
        2.times { |i| Fabricate(:post, post_number: i + 1, topic: topic) }
        2.times { |i| Fabricate(:whisper, post_number: i + 3, topic: topic) }
        Fabricate(:post, post_number: 5, topic: topic)

        expect(TopicView.new(1234, user, post_number: 5, limit: 2).canonical_path).to eql(
          "/1234?page=2",
        )
      end

      it "generates canonical path correctly for mega topics" do
        2.times { |i| Fabricate(:post, post_number: i + 1, topic: topic) }
        2.times { |i| Fabricate(:whisper, post_number: i + 3, topic: topic) }
        Fabricate(:post, post_number: 5, topic: topic)

        expect(
          TopicView.new(1234, user, post_number: 5, limit: 2, is_mega_topic: true).canonical_path,
        ).to eql("/1234?page=3")
      end
    end

    describe "#next_page" do
      let!(:post) { Fabricate(:post, topic: topic, user: user) }
      let!(:post2) { Fabricate(:post, topic: topic, user: user) }
      let!(:post3) { Fabricate(:post, topic: topic, user: user) }
      let!(:post4) { Fabricate(:post, topic: topic, user: user) }
      let!(:post5) { Fabricate(:post, topic: topic, user: user) }

      before { TopicView.stubs(:chunk_size).returns(2) }

      it "returns the next page" do
        expect(TopicView.new(topic.id, user, { post_number: post.post_number }).next_page).to eql(3)
      end
    end

    describe ".post_counts_by_user" do
      it "returns the two posters with their appropriate counts" do
        SiteSetting.whispers_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"
        Fabricate(:post, topic: topic, user: evil_trout, post_type: Post.types[:whisper])
        # Should not be counted
        Fabricate(
          :post,
          topic: topic,
          user: evil_trout,
          post_type: Post.types[:whisper],
          action_code: "assign",
        )

        expect(TopicView.new(topic.id, admin).post_counts_by_user.to_a).to match_array(
          [[first_poster.id, 2], [evil_trout.id, 2]],
        )

        expect(TopicView.new(topic.id, first_poster).post_counts_by_user.to_a).to match_array(
          [[first_poster.id, 2], [evil_trout.id, 1]],
        )
      end

      it "doesn't return counts for posts with authors who have been deleted" do
        p2.user_id = nil
        p2.save!

        expect(topic_view.post_counts_by_user.to_a).to match_array([[first_poster.id, 2]])
      end
    end

    describe ".participants" do
      it "returns the two participants hashed by id" do
        expect(topic_view.participants.to_a).to match_array(
          [[first_poster.id, first_poster], [evil_trout.id, evil_trout]],
        )
      end
    end

    describe ".participant_count" do
      it "uses the cached participant count on mega topics" do
        topic.update!(posts_count: TopicView::MEGA_TOPIC_POSTS_COUNT, participant_count: 42)

        expect(topic_view.participant_count).to eq(42)
      end
    end

    describe ".all_post_actions" do
      it "is blank at first" do
        expect(topic_view.all_post_actions).to be_blank
      end

      it "returns the like" do
        PostActionCreator.like(evil_trout, p1)
        expect(topic_view.all_post_actions[p1.id][PostActionType.types[:like]]).to be_present
      end
    end

    describe ".read?" do
      it "tracks correctly" do
        # anon is assumed to have read everything
        expect(TopicView.new(topic.id).read?(1)).to eq(true)

        # random user has nothing
        expect(topic_view.read?(1)).to eq(false)

        evil_trout.created_at = 2.days.ago

        # a real user that just read it should have it marked
        PostTiming.process_timings(evil_trout, topic.id, 1, [[1, 1000]])
        expect(TopicView.new(topic.id, evil_trout).read?(1)).to eq(true)
        expect(TopicView.new(topic.id, evil_trout).topic_user).to be_present
      end
    end

    describe "#bookmarks for regular bookmarks" do
      let!(:user) { Fabricate(:user) }
      let!(:bookmark1) do
        Fabricate(:bookmark, bookmarkable: Fabricate(:post, topic: topic), user: user)
      end
      let!(:bookmark2) do
        Fabricate(:bookmark, bookmarkable: Fabricate(:post, topic: topic), user: user)
      end
      let!(:bookmark3) { Fabricate(:bookmark, bookmarkable: Fabricate(:post, topic: topic)) }

      it "returns all the bookmarks in the topic for a user" do
        expect(TopicView.new(topic.id, user).bookmarks.pluck(:id)).to match_array(
          [bookmark1.id, bookmark2.id],
        )
      end

      it "returns [] for anon users" do
        expect(TopicView.new(topic.id, nil).bookmarks.pluck(:id)).to eq([])
      end
    end

    describe "#bookmarks for next-business-day reminders" do
      let!(:user) { Fabricate(:user) }
      let!(:bookmark1) do
        Fabricate(:bookmark_next_business_day_reminder, bookmarkable: topic.first_post, user: user)
      end
      let!(:bookmark2) do
        Fabricate(
          :bookmark_next_business_day_reminder,
          bookmarkable: topic.posts.order(:post_number)[1],
          user: user,
        )
      end

      it "gets the first post bookmark reminder at for the user" do
        topic_view = TopicView.new(topic.id, user)

        first, second = topic_view.bookmarks.sort_by(&:id)
        expect(first[:bookmarkable_id]).to eq(bookmark1.bookmarkable_id)
        expect(first[:reminder_at]).to eq_time(bookmark1.reminder_at)
        expect(second[:bookmarkable_id]).to eq(bookmark2.bookmarkable_id)
        expect(second[:reminder_at]).to eq_time(bookmark2.reminder_at)
      end

      context "when the topic is deleted" do
        it "returns []" do
          topic_view = TopicView.new(topic, user)
          expect(topic_view.bookmarks).to match_array([bookmark1, bookmark2])
          PostDestroyer.new(Fabricate(:admin), topic.first_post).destroy
          topic.reload
          topic_view.instance_variable_set(:@bookmarks, nil)
          expect(topic_view.bookmarks).to eq([])
        end
      end

      context "when one of the posts is deleted" do
        it "does not return that post's bookmark" do
          topic_view = TopicView.new(topic, user)
          PostDestroyer.new(Fabricate(:admin), topic.posts.second).destroy
          topic.reload

          expect(topic_view.bookmarks.length).to eq(1)
          first = topic_view.bookmarks.first
          expect(first[:bookmarkable_id]).to eq(bookmark1.bookmarkable_id)
          expect(first[:reminder_at]).to eq_time(bookmark1.reminder_at)
        end
      end
    end

    describe ".topic_user" do
      it "returns nil when there is no user" do
        expect(TopicView.new(topic.id, nil).topic_user).to be_blank
      end
    end

    describe "#recent_posts" do
      before do
        24.times do |t| # our let()s have already created 3
          Fabricate(:post, topic: topic, user: first_poster, created_at: t.seconds.from_now)
        end
      end

      it "returns at most 25 recent posts ordered newest first" do
        recent_posts = topic_view.recent_posts

        # count
        expect(recent_posts.count).to eq(25)

        # ordering
        expect(recent_posts.include?(p1)).to eq(false)
        expect(recent_posts.include?(p3)).to eq(true)
        expect(recent_posts.first.created_at).to be > recent_posts.last.created_at
      end
    end
  end

  describe "whispers" do
    it "handles their visibility properly" do
      SiteSetting.whispers_allowed_groups = "#{Group::AUTO_GROUPS[:staff]}"
      p1 = Fabricate(:post, topic: topic, user: evil_trout)
      p2 = Fabricate(:post, topic: topic, user: evil_trout, post_type: Post.types[:whisper])
      p3 = Fabricate(:post, topic: topic, user: evil_trout)

      ch_posts = TopicView.new(topic.id, evil_trout).posts
      expect(ch_posts.map(&:id)).to eq([p1.id, p3.id])

      anon_posts = TopicView.new(topic.id).posts
      expect(anon_posts.map(&:id)).to eq([p1.id, p3.id])

      admin_posts = TopicView.new(topic.id, moderator).posts
      expect(admin_posts.map(&:id)).to eq([p1.id, p2.id, p3.id])
    end
  end

  describe "#posts" do
    # Create the posts in a different order than the sort_order
    let!(:p5) { Fabricate(:post, topic: topic, user: evil_trout) }
    let!(:p2) { Fabricate(:post, topic: topic, user: evil_trout) }
    let!(:p6) { Fabricate(:post, topic: topic, user: user, deleted_at: Time.now) }
    let!(:p4) { Fabricate(:post, topic: topic, user: evil_trout, deleted_at: Time.now) }
    let!(:p1) { Fabricate(:post, topic: topic, user: first_poster) }
    let!(:p7) { Fabricate(:post, topic: topic, user: evil_trout, deleted_at: Time.now) }
    let!(:p3) { Fabricate(:post, topic: topic, user: first_poster) }

    before do
      TopicView.stubs(:chunk_size).returns(3)

      # Update them to the sort order we're checking for
      [p1, p2, p3, p4, p5, p6, p7].each_with_index do |p, idx|
        p.sort_order = idx + 1
        p.save
      end
      p6.user_id = nil # user got nuked
      p6.save!
    end

    describe "contains_gaps?" do
      it "returns the requested topic view" do
        # does not contain contains_gaps with default filtering
        expect(topic_view.contains_gaps?).to eq(false)
        # contains contains_gaps when filtered by username" do
        expect(
          TopicView.new(topic.id, evil_trout, username_filters: ["eviltrout"]).contains_gaps?,
        ).to eq(true)
        # contains contains_gaps when filtered by summary
        expect(TopicView.new(topic.id, evil_trout, filter: "summary").contains_gaps?).to eq(true)
        # contains contains_gaps when filtered by best
        expect(TopicView.new(topic.id, evil_trout, best: 5).contains_gaps?).to eq(true)
      end
    end

    it "#restricts to correct topic" do
      t2 = Fabricate(:topic)

      category = Fabricate(:category, name: "my test")
      category.set_permissions(Group[:admins] => :full)
      category.save

      topic.category_id = category.id
      topic.save!

      expect { TopicView.new(topic.id, evil_trout).posts.count }.to raise_error(
        Discourse::InvalidAccess,
      )

      expect(TopicView.new(t2.id, evil_trout, post_ids: [p1.id, p2.id]).posts.count).to eq(0)
    end

    describe "#filter_posts_paged" do
      before { TopicView.stubs(:chunk_size).returns(2) }

      it "returns correct posts for all pages" do
        expect(topic_view.filter_posts_paged(1)).to eq([p1, p2])
        expect(topic_view.filter_posts_paged(2)).to eq([p3, p5])
        expect(topic_view.filter_posts_paged(3)).to eq([])
        expect(topic_view.filter_posts_paged(100)).to eq([])
      end
    end

    describe "#filter_posts_by_post_number" do
      def create_topic_view(post_number)
        TopicView.new(topic.id, evil_trout, filter_post_number: post_number, asc: asc)
      end

      describe "ascending" do
        let(:asc) { true }

        it "returns the expected posts" do
          topic_view = create_topic_view(p3.post_number)

          expect(topic_view.posts).to eq([p5])

          topic_view = create_topic_view(p6.post_number)
          expect(topic_view.posts).to eq([])
        end
      end

      describe "descending" do
        let(:asc) { false }

        it "returns the expected posts" do
          topic_view = create_topic_view(p7.post_number)

          expect(topic_view.posts).to eq([p5, p3, p2])

          topic_view = create_topic_view(p2.post_number)

          expect(topic_view.posts).to eq([p1])
        end
      end
    end

    describe "filter_posts_near" do
      def topic_view_near(post, user = evil_trout, show_deleted: false)
        TopicView.new(topic.id, user, post_number: post.post_number, show_deleted: show_deleted)
      end

      it "snaps to the lower boundary" do
        near_view = topic_view_near(p1)
        expect(near_view.desired_post).to eq(p1)
        expect(near_view.posts).to eq([p1, p2, p3])
        expect(near_view.contains_gaps?).to eq(false)
      end

      it "snaps to the upper boundary" do
        near_view = topic_view_near(p5)
        expect(near_view.desired_post).to eq(p5)
        expect(near_view.posts).to eq([p2, p3, p5])
        expect(near_view.contains_gaps?).to eq(false)
      end

      it "returns the posts in the middle" do
        near_view = topic_view_near(p2)
        expect(near_view.desired_post).to eq(p2)
        expect(near_view.posts).to eq([p1, p2, p3])
        expect(near_view.contains_gaps?).to eq(false)
      end

      describe "when post_number is too large" do
        it "snaps to the lower boundary" do
          near_view = TopicView.new(topic.id, evil_trout, post_number: 99_999_999)

          expect(near_view.desired_post).to eq(p2)
          expect(near_view.posts).to eq([p2, p3, p5])
          expect(near_view.contains_gaps?).to eq(false)
        end
      end

      it "gaps deleted posts to an admin" do
        near_view = topic_view_near(p3, admin)
        expect(near_view.desired_post).to eq(p3)
        expect(near_view.posts).to eq([p2, p3, p5])
        expect(near_view.gaps.before).to eq(p5.id => [p4.id])
        expect(near_view.gaps.after).to eq(p5.id => [p6.id, p7.id])
      end

      it "returns deleted posts to an admin with show_deleted" do
        near_view = topic_view_near(p3, admin, show_deleted: true)
        expect(near_view.desired_post).to eq(p3)
        expect(near_view.posts).to eq([p2, p3, p4])
        expect(near_view.contains_gaps?).to eq(false)
      end

      it "gaps deleted posts by nuked users to an admin" do
        near_view = topic_view_near(p5, admin)
        expect(near_view.desired_post).to eq(p5)
        # note: both p4 and p6 get skipped
        expect(near_view.posts).to eq([p2, p3, p5])
        expect(near_view.gaps.before).to eq(p5.id => [p4.id])
        expect(near_view.gaps.after).to eq(p5.id => [p6.id, p7.id])
      end

      it "returns deleted posts by nuked users to an admin with show_deleted" do
        near_view = topic_view_near(p5, admin, show_deleted: true)
        expect(near_view.desired_post).to eq(p5)
        expect(near_view.posts).to eq([p4, p5, p6])
        expect(near_view.contains_gaps?).to eq(false)
      end

      context "when 'posts per page' exceeds the number of posts" do
        before { TopicView.stubs(:chunk_size).returns(100) }

        it "returns all the posts" do
          near_view = topic_view_near(p5)
          expect(near_view.posts).to eq([p1, p2, p3, p5])
          expect(near_view.contains_gaps?).to eq(false)
        end

        it "gaps deleted posts to admins" do
          near_view = topic_view_near(p5, admin)
          expect(near_view.posts).to eq([p1, p2, p3, p5])
          expect(near_view.gaps.before).to eq(p5.id => [p4.id])
          expect(near_view.gaps.after).to eq(p5.id => [p6.id, p7.id])
        end

        it "returns deleted posts to admins" do
          near_view = topic_view_near(p5, admin, show_deleted: true)
          expect(near_view.posts).to eq([p1, p2, p3, p4, p5, p6, p7])
          expect(near_view.contains_gaps?).to eq(false)
        end
      end
    end
  end

  describe "page_title" do
    fab!(:tag1) { Fabricate(:tag, staff_topic_count: 0, public_topic_count: 0) }
    fab!(:tag2) { Fabricate(:tag, staff_topic_count: 2, public_topic_count: 2) }
    fab!(:op_post) { Fabricate(:post, topic: topic) }
    fab!(:post1) { Fabricate(:post, topic: topic) }
    fab!(:whisper) { Fabricate(:post, topic: topic, post_type: Post.types[:whisper]) }

    subject { TopicView.new(topic.id, evil_trout).page_title }

    context "when a post number is specified" do
      context "with admins" do
        it "see post number and username for all posts" do
          title = TopicView.new(topic.id, admin, post_number: 0).page_title
          expect(title).to eq(topic.title)
          title = TopicView.new(topic.id, admin, post_number: 1).page_title
          expect(title).to eq(topic.title)

          title = TopicView.new(topic.id, admin, post_number: 2).page_title
          expect(title).to eq("#{topic.title} - #2 by #{post1.user.username}")
          title = TopicView.new(topic.id, admin, post_number: 3).page_title
          expect(title).to eq("#{topic.title} - #3 by #{whisper.user.username}")
        end
      end

      context "with regular users" do
        it "see post number and username for regular posts" do
          title = TopicView.new(topic.id, evil_trout, post_number: 0).page_title
          expect(title).to eq(topic.title)
          title = TopicView.new(topic.id, evil_trout, post_number: 1).page_title
          expect(title).to eq(topic.title)

          title = TopicView.new(topic.id, evil_trout, post_number: 2).page_title
          expect(title).to eq("#{topic.title} - #2 by #{post1.user.username}")
        end

        it "see only post number for whisper posts" do
          title = TopicView.new(topic.id, evil_trout, post_number: 3).page_title
          expect(title).to eq("#{topic.title} - #3")
          post2 = Fabricate(:post, topic: topic)
          topic.reload
          title = TopicView.new(topic.id, evil_trout, post_number: 3).page_title
          expect(title).to eq("#{topic.title} - #3")
          title = TopicView.new(topic.id, evil_trout, post_number: 4).page_title
          expect(title).to eq("#{topic.title} - #4 by #{post2.user.username}")
        end
      end
    end

    context "when a page number is specified" do
      it "does not include the page number for first page" do
        title = TopicView.new(topic.id, admin, page: 1).page_title
        expect(title).to eq("#{topic.title}")
      end

      it "includes page number for subsequent pages" do
        title = TopicView.new(topic.id, admin, page: 2).page_title
        expect(title).to eq("#{topic.title} - #{I18n.t("page_num", num: 2)}")
      end
    end

    context "with uncategorized topic" do
      context "when topic_page_title_includes_category is false" do
        before { SiteSetting.topic_page_title_includes_category = false }

        it { is_expected.to eq(topic.title) }
      end

      context "when topic_page_title_includes_category is true" do
        before { SiteSetting.topic_page_title_includes_category = true }

        it { is_expected.to eq(topic.title) }

        context "with tagged topic" do
          before { topic.tags << [tag1, tag2] }

          context "with tagging enabled" do
            before { SiteSetting.tagging_enabled = true }

            it { is_expected.to start_with(topic.title) }
            it { is_expected.not_to include(tag1.name) }
            it { is_expected.to end_with(tag2.name) } # tag2 has higher topic count
          end

          context "with tagging disabled" do
            before { SiteSetting.tagging_enabled = false }

            it { is_expected.to start_with(topic.title) }
            it { is_expected.not_to include(tag1.name) }
            it { is_expected.not_to include(tag2.name) }
          end

          context "with restricted tags" do
            let(:tag_group) { Fabricate.build(:tag_group) }
            let(:tag_group_permission) do
              Fabricate.build(:tag_group_permission, tag_group: tag_group)
            end

            before do
              SiteSetting.tagging_enabled = true
              # avoid triggering a `before_create` callback in `TagGroup` which
              # messes with permissions
              tag_group.tag_group_permissions << tag_group_permission
              tag_group.save!
              tag_group_permission.tag_group.tags << tag2
            end

            it { is_expected.not_to include(tag2.name) }
            it { is_expected.to include(tag1.name) }
          end
        end
      end
    end

    context "with a tagged personal message" do
      fab!(:pm) { Fabricate(:private_message_topic, user: user) }
      fab!(:pm_post) { Fabricate(:post, topic: pm) }

      before do
        SiteSetting.tagging_enabled = true
        SiteSetting.topic_page_title_includes_category = true
        pm.tags << tag2
      end

      it "does not include the tag for participants who cannot tag personal messages" do
        expect(TopicView.new(pm.id, user).page_title).not_to include(tag2.name)
      end

      it "includes the tag for participants who can tag personal messages" do
        SiteSetting.pm_tags_allowed_for_groups = Group::AUTO_GROUPS[:trust_level_0]

        expect(TopicView.new(pm.id, user).page_title).to end_with(tag2.name)
      end
    end

    context "with categorized topic" do
      let(:category) { Fabricate(:category) }

      before { topic.update(category_id: category.id) }

      context "when topic_page_title_includes_category is false" do
        before { SiteSetting.topic_page_title_includes_category = false }

        it { is_expected.to eq(topic.title) }
      end

      context "when topic_page_title_includes_category is true" do
        before { SiteSetting.topic_page_title_includes_category = true }

        it { is_expected.to start_with(topic.title) }
        it { is_expected.to end_with(category.name) }

        context "with tagged topic" do
          before do
            SiteSetting.tagging_enabled = true
            topic.tags << [tag1, tag2]
          end

          it { is_expected.to start_with(topic.title) }
          it { is_expected.to end_with(category.name) }
          it { is_expected.not_to include(tag1.name) }
          it { is_expected.not_to include(tag2.name) }
        end
      end
    end
  end

  describe "#filtered_post_stream" do
    let!(:post) { Fabricate(:post, topic: topic, user: first_poster, created_at: 18.hours.ago) }
    let!(:post2) { Fabricate(:post, topic: topic, user: evil_trout, created_at: 6.hours.ago) }
    let!(:post3) { Fabricate(:post, topic: topic, user: first_poster) }

    it "returns the expected columns" do
      expect(topic_view.filtered_post_stream).to eq([[post.id, 1], [post2.id, 0], [post3.id, 0]])
    end

    describe "for mega topics" do
      it "returns the expected columns" do
        stub_const(TopicView, "MEGA_TOPIC_POSTS_COUNT", 2) do
          expect(topic_view.filtered_post_stream).to eq([post.id, post2.id, post3.id])
        end
      end
    end
  end

  describe "#filtered_post_id" do
    it "returns the expected ID" do
      post = Fabricate(:post, topic: topic)

      expect(topic_view.filtered_post_id(nil)).to eq(nil)
      expect(topic_view.filtered_post_id(post.post_number)).to eq(post.id)
    end
  end

  describe "#last_post_id" do
    let!(:p3) { Fabricate(:post, topic: topic) }
    let!(:p2) { Fabricate(:post, topic: topic) }
    let!(:p1) { Fabricate(:post, topic: topic) }

    before { [p1, p2, p3].each_with_index { |post, index| post.update!(sort_order: index + 1) } }

    it "returns the expected ID" do
      expect(topic_view.last_post_id).to eq(p3.id)
    end
  end

  describe "#read_time" do
    let!(:post) { Fabricate(:post, topic: topic) }

    before do
      PostCreator.create!(
        Discourse.system_user,
        topic_id: topic.id,
        raw: "![image|100x100](upload://upload.png)",
      )
      topic_view.topic.reload
    end

    it "returns the expected read time" do
      SiteSetting.read_time_word_count = 500
      expect(topic_view.read_time).to eq(1)

      SiteSetting.read_time_word_count = 0
      expect(topic_view.read_time).to eq(nil)
    end
  end

  describe "#mentioned_users" do
    it "works with capitalized usernames" do
      user = Fabricate(:user, username: "JoJo")
      post_1 = Fabricate(:post, topic: topic, raw: "Hey @#{user.username}")

      view = TopicView.new(topic.id, user).mentioned_users

      expect(view[post_1.id]).to eq([user])
    end
  end

  describe "#image_url" do
    fab!(:op_upload, :image_upload)
    fab!(:post3_upload, :image_upload)

    fab!(:post1) { Fabricate(:post, topic: topic) }
    fab!(:post2) { Fabricate(:post, topic: topic) }
    fab!(:post3) do
      Fabricate(:post, topic: topic)
        .tap { |p| p.update_column(:image_upload_id, post3_upload.id) }
        .reload
    end

    def topic_view_for_post(post_number)
      TopicView.new(topic.id, evil_trout, post_number: post_number)
    end

    context "when op has an image" do
      before do
        topic.update_column(:image_upload_id, op_upload.id)
        post1.update_column(:image_upload_id, op_upload.id)
      end

      it "uses the topic image for op and posts image when they have one" do
        expect(topic_view_for_post(1).image_url).to end_with(op_upload.url)
        expect(topic_view_for_post(2).image_url).to eq(nil)
        expect(topic_view_for_post(3).image_url).to end_with(post3_upload.url)
      end
    end

    context "when op has no image" do
      it "returns nil when posts have no image" do
        expect(topic_view_for_post(1).image_url).to eq(nil)
        expect(topic_view_for_post(2).image_url).to eq(nil)
        expect(topic_view_for_post(3).image_url).to end_with(post3_upload.url)
      end

      it "uses the generated OG image only for eligible topics" do
        SiteSetting.generate_topic_og_image = true
        og_upload = Fabricate(:image_upload)
        topic.update_column(:og_image_upload_id, og_upload.id)

        expect(topic_view_for_post(1).image_url).to end_with(og_upload.url)

        private_category = Fabricate(:private_category, group: Fabricate(:group))
        topic.update_column(:category_id, private_category.id)

        expect(TopicView.new(topic.id, admin, post_number: 1).image_url).to eq(nil)
      end
    end
  end

  describe "#show_read_indicator?" do
    let(:topic) { Fabricate(:topic) }
    let(:pm_topic) { Fabricate(:private_message_topic) }

    it "shows read indicator for private messages" do
      group = Fabricate(:group, users: [admin], publish_read_state: true)
      pm_topic.topic_allowed_groups = [Fabricate.build(:topic_allowed_group, group: group)]

      topic_view = TopicView.new(pm_topic.id, admin)
      expect(topic_view.show_read_indicator?).to be_truthy
    end

    it "does not show read indicator if current_user cannot see members of the read state group" do
      user = Fabricate(:user)
      group =
        Fabricate(
          :group,
          users: [user],
          publish_read_state: true,
          members_visibility_level: Group.visibility_levels[:staff],
        )
      pm_topic.topic_allowed_groups = [Fabricate.build(:topic_allowed_group, group: group)]

      topic_view = TopicView.new(pm_topic.id, user)
      expect(topic_view.show_read_indicator?).to be_falsey
    end

    it "does not show read indicator if groups do not have read indicator enabled" do
      topic_view = TopicView.new(pm_topic.id, admin)
      expect(topic_view.show_read_indicator?).to be_falsey
    end

    it "does not show read indicator for topics with allowed groups" do
      group = Fabricate(:group, users: [admin], publish_read_state: true)
      topic.topic_allowed_groups = [Fabricate.build(:topic_allowed_group, group: group)]

      topic_view = TopicView.new(topic.id, admin)
      expect(topic_view.show_read_indicator?).to be_falsey
    end
  end

  describe "#reviewable_counts" do
    it "exclude posts queued because the category needs approval" do
      category =
        Fabricate.create(
          :category,
          user: admin,
          category_setting_attributes: {
            require_topic_approval: true,
          },
        )
      manager =
        NewPostManager.new(
          user,
          raw: "to the handler I say enqueue me!",
          title: "this is the title of the queued post",
          category: category.id,
        )
      result = manager.perform
      reviewable = result.reviewable
      reviewable.perform(admin, :approve_post)

      topic_view = TopicView.new(reviewable.topic, admin)

      expect(topic_view.reviewable_counts).to be_empty
    end

    it "include posts queued for other reasons" do
      Fabricate(:watched_word, word: "darn", action: WatchedWord.actions[:require_approval])
      manager =
        NewPostManager.new(
          user,
          raw: "this is darn new post content",
          title: "this is the title of the queued post",
        )
      result = manager.perform
      reviewable = result.reviewable
      reviewable.perform(admin, :approve_post)

      topic_view = TopicView.new(reviewable.topic, admin)

      expect(topic_view.reviewable_counts.keys).to contain_exactly(reviewable.target_id)
    end
  end

  describe ".apply_custom_default_scope" do
    fab!(:post) { Fabricate(:post, topic: topic, created_at: 2.hours.ago) }
    fab!(:post_2) { Fabricate(:post, topic: topic, created_at: 1.hour.ago) }

    after { TopicView.reset_custom_default_scopes }

    it "allows a custom default scope to be configured" do
      topic_view = TopicView.new(topic, admin)

      expect(topic_view.filtered_post_ids).to eq([post.id, post_2.id])

      TopicView.apply_custom_default_scope do |scope, _|
        scope.unscope(:order).order("posts.created_at DESC")
      end

      topic_view = TopicView.new(topic, admin)

      expect(topic_view.filtered_post_ids).to eq([post_2.id, post.id])
    end
  end

  describe "#queued_posts_enabled?" do
    subject(:topic_view) { described_class.new(topic, user) }

    let(:topic) { Fabricate(:topic) }
    let(:user) { Fabricate(:user) }
    let(:category) { topic.category }

    before { NewPostManager.stubs(:queue_enabled?).returns(queue_enabled) }

    context "when queue is enabled globally" do
      let(:queue_enabled) { true }

      it { expect(topic_view.queued_posts_enabled?).to be(true) }
    end

    context "when queue is not enabled globally" do
      let(:queue_enabled) { false }

      context "when category is moderated" do
        before do
          category.require_reply_approval = true
          category.save!
        end

        it { expect(topic_view.queued_posts_enabled?).to be(true) }
      end

      context "when category is not moderated" do
        it { expect(topic_view.queued_posts_enabled?).to be(false) }
      end
    end
  end

  describe "plugin modifiers" do
    let(:plugin) { Plugin::Instance.new }

    context "with topic_view_link_counts modifier registered" do
      let(:modifier) do
        Proc.new do |link_counts|
          link_counts["hijacked hehe"] = true
          link_counts
        end
      end

      it "allows modifications to link_counts" do
        expect(TopicView.new(topic).link_counts).to eq({})

        plugin.register_modifier(:topic_view_link_counts, &modifier)

        expect(TopicView.new(topic).link_counts).to eq({ "hijacked hehe" => true })
      ensure
        DiscoursePluginRegistry.unregister_modifier(plugin, :topic_view_link_counts, &modifier)
      end
    end

    context "with topic_view_suggested_topics_options modifier" do
      let!(:topic1) { Fabricate(:topic) }
      let!(:topic2) { Fabricate(:topic) }
      let(:modifier) do
        Proc.new do |suggested_options, inner_topic_view|
          suggested_options.merge(include_random: false)
        end
      end

      it "allows modifications to suggested topics (disabling of random suggested)" do
        expect(TopicView.new(topic1).suggested_topics.topics.count).to be > 0

        plugin.register_modifier(:topic_view_suggested_topics_options, &modifier)

        expect(TopicView.new(topic1).suggested_topics.topics.count).to eq(0)
      ensure
        DiscoursePluginRegistry.unregister_modifier(
          plugin,
          :topic_view_suggested_topics_options,
          &modifier
        )
      end
    end
  end

  describe "#localized_oneboxes" do
    fab!(:reader) { Fabricate(:user, locale: "ja") }
    fab!(:source_topic, :topic)
    fab!(:source_post) do
      Fabricate(:post, topic: source_topic, post_number: 1, locale: "ja", raw: "見てください")
    end

    fab!(:linked_topic) { Fabricate(:topic, title: "Sun Tzu's strategies", locale: "en") }
    fab!(:linked_first_post) do
      Fabricate(
        :post,
        topic: linked_topic,
        post_number: 1,
        locale: "en",
        raw: "Subdue the enemy without fighting.",
      )
    end
    fab!(:linked_second_post) do
      Fabricate(
        :post,
        topic: linked_topic,
        post_number: 2,
        locale: "en",
        raw: "Every battle is won before it is fought.",
      )
    end

    def link_to(post, **overrides)
      TopicLink.create!(
        {
          topic: source_topic,
          post: source_post,
          user: source_post.user,
          url: post.url,
          domain: Discourse.current_hostname,
          internal: true,
          # onebox cards are extracted as quote links (aside.quote)
          quote: true,
          reflection: false,
          link_topic_id: post.topic_id,
          link_post_id: post.id,
        }.merge(overrides),
      )
    end

    def localized_oneboxes_for(post, viewer: reader)
      I18n.with_locale(:ja) { TopicView.new(post.topic_id, viewer).localized_oneboxes[post.id] }
    end

    before { SiteSetting.content_localization_enabled = true }

    it "returns the translated title and preview for an internal onebox" do
      Fabricate(:topic_localization, topic: linked_topic, locale: "ja", title: "孫子の兵法")
      Fabricate(:post_localization, post: linked_first_post, locale: "ja", cooked: "<p>戦わずして勝つ</p>")
      link_to(linked_first_post)

      entries = localized_oneboxes_for(source_post)

      expect(entries.size).to eq(1)
      expect(entries.first[:topic_id]).to eq(linked_topic.id)
      expect(entries.first[:post_number]).to eq(1)
      expect(entries.first[:title]).to eq("孫子の兵法")
      expect(entries.first[:excerpt]).to include("戦わずして勝つ")
    end

    it "produces a sanitized excerpt (no script/event-handler markup)" do
      Fabricate(:topic_localization, topic: linked_topic, locale: "ja", title: "孫子の兵法")
      Fabricate(
        :post_localization,
        post: linked_first_post,
        locale: "ja",
        cooked: "<p>安全な要約<script>alert(1)</script><img src=x onerror=alert(2)></p>",
      )
      link_to(linked_first_post)

      excerpt = localized_oneboxes_for(source_post).first[:excerpt]

      expect(excerpt).to include("安全な要約")
      expect(excerpt).not_to include("<script")
      expect(excerpt).not_to include("onerror")
    end

    it "uses the linked post's own translation, not another post's" do
      Fabricate(:topic_localization, topic: linked_topic, locale: "ja", title: "孫子の兵法")
      Fabricate(:post_localization, post: linked_first_post, locale: "ja", cooked: "<p>戦わずして勝つ</p>")
      Fabricate(:post_localization, post: linked_second_post, locale: "ja", cooked: "<p>戦う前に勝つ</p>")
      link_to(linked_second_post)

      entry = localized_oneboxes_for(source_post).first

      expect(entry[:post_number]).to eq(2)
      expect(entry[:excerpt]).to include("戦う前に勝つ")
      expect(entry[:excerpt]).not_to include("戦わずして勝つ")
    end

    it "localizes a topic-level onebox whose link_post_id was never recorded" do
      Fabricate(:topic_localization, topic: linked_topic, locale: "ja", title: "孫子の兵法")
      Fabricate(:post_localization, post: linked_first_post, locale: "ja", cooked: "<p>戦わずして勝つ</p>")
      link_to(linked_first_post, link_post_id: nil)

      entry = localized_oneboxes_for(source_post).first

      expect(entry[:post_number]).to eq(1)
      expect(entry[:title]).to eq("孫子の兵法")
      expect(entry[:excerpt]).to include("戦わずして勝つ")
    end

    it "prefers the exact locale over a regional variant" do
      Fabricate(:topic_localization, topic: linked_topic, locale: "ja", title: "正確な日本語タイトル")
      Fabricate(:topic_localization, topic: linked_topic, locale: "ja_JP", title: "地域別の日本語タイトル")
      link_to(linked_first_post)

      entry = localized_oneboxes_for(source_post).first

      expect(entry[:title]).to eq("正確な日本語タイトル")
    end

    it "sends only the title when the linked post has no translation" do
      Fabricate(:topic_localization, topic: linked_topic, locale: "ja", title: "孫子の兵法")
      link_to(linked_first_post)

      entry = localized_oneboxes_for(source_post).first

      expect(entry[:title]).to eq("孫子の兵法")
      expect(entry).not_to have_key(:excerpt)
    end

    it "returns nothing when there is no translation" do
      link_to(linked_first_post)

      expect(localized_oneboxes_for(source_post)).to be_blank
    end

    it "returns nothing when the linked topic is already in the reader's language" do
      linked_topic.update!(locale: "ja")
      Fabricate(:topic_localization, topic: linked_topic, locale: "ja", title: "孫子の兵法")
      link_to(linked_first_post)

      expect(localized_oneboxes_for(source_post)).to be_blank
    end

    it "returns nothing when content localization is disabled" do
      SiteSetting.content_localization_enabled = false
      Fabricate(:topic_localization, topic: linked_topic, locale: "ja", title: "孫子の兵法")
      link_to(linked_first_post)

      expect(localized_oneboxes_for(source_post)).to be_blank
    end

    it "skips posts the reader sees translated (their cards are localized at cook time)" do
      source_post.update!(locale: "en")
      Fabricate(:post_localization, post: source_post, locale: "ja", raw: "翻訳", cooked: "<p>翻訳</p>")
      Fabricate(:topic_localization, topic: linked_topic, locale: "ja", title: "孫子の兵法")
      link_to(linked_first_post)

      expect(localized_oneboxes_for(source_post)).to be_blank
    end

    it "localizes oneboxes in an untranslated post viewed in a foreign language" do
      # source post is English with no Japanese translation, so the reader sees
      # its original cooked — its oneboxes should still be localized.
      source_post.update!(locale: "en")
      Fabricate(:topic_localization, topic: linked_topic, locale: "ja", title: "孫子の兵法")
      Fabricate(:post_localization, post: linked_first_post, locale: "ja", cooked: "<p>戦わずして勝つ</p>")
      link_to(linked_first_post)

      entry = localized_oneboxes_for(source_post).first

      expect(entry[:title]).to eq("孫子の兵法")
      expect(entry[:excerpt]).to include("戦わずして勝つ")
    end

    context "with visibility restrictions" do
      it "does not expose a topic the reader cannot see" do
        secured_category = Fabricate(:category)
        secured_category.set_permissions(staff: :full)
        secured_category.save!
        linked_topic.update!(category: secured_category)
        Fabricate(:topic_localization, topic: linked_topic, locale: "ja", title: "孫子の兵法")
        link_to(linked_first_post)

        expect(localized_oneboxes_for(source_post)).to be_blank
      end

      it "does not expose a private message" do
        pm = Fabricate(:private_message_topic, title: "Secret plans")
        pm_post = Fabricate(:post, topic: pm, post_number: 1, locale: "en")
        Fabricate(:topic_localization, topic: pm, locale: "ja", title: "秘密")
        link_to(pm_post)

        expect(localized_oneboxes_for(source_post)).to be_blank
      end

      it "does not expose a deleted linked post" do
        Fabricate(:topic_localization, topic: linked_topic, locale: "ja", title: "孫子の兵法")
        Fabricate(
          :post_localization,
          post: linked_first_post,
          locale: "ja",
          cooked: "<p>戦わずして勝つ</p>",
        )
        link_to(linked_first_post)
        linked_first_post.trash!

        expect(localized_oneboxes_for(source_post)).to be_blank
      end

      it "does not expose a hidden linked post" do
        Fabricate(:topic_localization, topic: linked_topic, locale: "ja", title: "孫子の兵法")
        Fabricate(
          :post_localization,
          post: linked_first_post,
          locale: "ja",
          cooked: "<p>戦わずして勝つ</p>",
        )
        link_to(linked_first_post)
        linked_first_post.update!(hidden: true)

        expect(localized_oneboxes_for(source_post)).to be_blank
      end

      it "requires anonymous visibility for a cross-category linked topic" do
        # mirrors Oneboxer.local_topic: a card to a different category is only
        # baked when anonymous can see it, so we must not emit swap data for a
        # staff-only topic even to a staff reader.
        secured_category = Fabricate(:category)
        secured_category.set_permissions(staff: :full)
        secured_category.save!
        linked_topic.update!(category: secured_category)
        Fabricate(:topic_localization, topic: linked_topic, locale: "ja", title: "孫子の兵法")
        link_to(linked_first_post)

        admin = Fabricate(:admin, locale: "ja")
        expect(localized_oneboxes_for(source_post, viewer: admin)).to be_blank
      end
    end

    it "localizes an internal onebox link regardless of the quote flag" do
      Fabricate(:topic_localization, topic: linked_topic, locale: "ja", title: "孫子の兵法")
      Fabricate(:post_localization, post: linked_first_post, locale: "ja", cooked: "<p>戦わずして勝つ</p>")
      link_to(linked_first_post, quote: false)

      entry = localized_oneboxes_for(source_post).first

      expect(entry[:title]).to eq("孫子の兵法")
      expect(entry[:excerpt]).to include("戦わずして勝つ")
    end

    it "ignores inbound reflection links" do
      Fabricate(:topic_localization, topic: linked_topic, locale: "ja", title: "孫子の兵法")
      link_to(linked_first_post, reflection: true)

      expect(localized_oneboxes_for(source_post)).to be_blank
    end
  end

  describe "loading a topic by ID" do
    it "loads the topic and its singular associations in one query" do
      SiteSetting.tagging_enabled = false
      SiteSetting.content_localization_enabled = false
      reply_user = Fabricate(:user)
      nested_record = Fabricate(:topic, user: first_poster, last_post_user_id: reply_user.id)
      nested = Fabricate(:nested_topic, topic: nested_record)
      shared_draft = Fabricate(:shared_draft, topic: nested_record)
      viewer = admin

      queries =
        track_sql_queries do
          found = described_class.new(nested_record.id.to_s, viewer, skip_post_loading: true).topic
          expect(found).to eq(nested_record)
          expect(found.category).to eq(nested_record.category)
          expect(found.shared_draft).to eq(shared_draft)
          expect(found.user).to eq(first_poster)
          expect(found.last_poster).to eq(reply_user)
          expect(found.nested_topic).to eq(nested)
        end

      topic_queries = queries.grep(/FROM "(?:topics|categories|shared_drafts|users|nested_topics)"/)
      expect(topic_queries).to contain_exactly(/FROM "topics".*JOIN/m)
    end

    it "casts topic IDs like find_by and handles invalid ones without database errors" do
      expect(described_class.new("#{topic.id}-some-slug").topic).to eq(topic)
      [nil, "", "not-an-id"].each do |id|
        expect { described_class.new(id) }.to raise_error(Discourse::NotFound)
      end
      queries =
        track_sql_queries do
          expect { described_class.new("999999999999999999999") }.to raise_error(
            Discourse::NotFound,
          )
        end
      expect(queries.grep(/FROM "topics"/)).to be_empty
    end
  end

  describe "#has_deleted?" do
    fab!(:admin)

    it "memoizes false and true results across repeated calls" do
      topic_with_reply = Fabricate(:topic)
      Fabricate(:post, topic: topic_with_reply)
      reply = Fabricate(:post, topic: topic_with_reply)

      tv_without_deleted = TopicView.new(topic_with_reply.id, admin)
      queries = track_sql_queries { expect(tv_without_deleted.has_deleted?).to eq(false) }
      expect(queries).to be_empty

      reply.trash!(admin)

      tv_with_deleted = TopicView.new(topic_with_reply.id, admin)
      queries = track_sql_queries { expect(tv_with_deleted.has_deleted?).to eq(true) }
      expect(queries).to be_empty
    end
  end
end
