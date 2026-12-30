# frozen_string_literal: true

RSpec.describe FastFabricator do
  def with_fast_fabricator_disabled
    previous = ENV["FAST_FABRICATOR"]
    ENV["FAST_FABRICATOR"] = "0"
    yield
  ensure
    ENV["FAST_FABRICATOR"] = previous
  end

  def comparable_attrs(record, ignored = [])
    record.reload.attributes.except(*ignored)
  end

  # Excludes per-record identifiers, random/sequenced strings, and wallclock timestamps
  # while comparing all remaining columns across user and child records.
  def user_parity_snapshot(user)
    user.reload
    group_users =
      GroupUser
        .where(user_id: user.id)
        .order(:group_id)
        .map do |membership|
          membership.attributes.except(
            "id",
            "user_id",
            "created_at",
            "updated_at",
            "first_unread_pm_at",
          )
        end

    {
      user:
        user.attributes.except(
          "id",
          "username",
          "username_lower",
          "name",
          "ip_address",
          "created_at",
          "updated_at",
        ),
      password_valid: user.confirm_password?("myawesomepassword"),
      user_email:
        comparable_attrs(
          user.primary_email,
          %w[id user_id email normalized_email created_at updated_at],
        ),
      normalized_email_matches:
        user.primary_email.normalized_email == UserEmail.normalize(user.email),
      user_option: comparable_attrs(user.user_option, %w[user_id]),
      user_stat: comparable_attrs(user.user_stat, %w[user_id new_since]),
      user_profile: comparable_attrs(user.user_profile, %w[user_id]),
      user_avatar: comparable_attrs(user.user_avatar, %w[id user_id created_at updated_at]),
      email_token:
        comparable_attrs(
          user.email_tokens.first,
          %w[id user_id email token_hash created_at updated_at],
        ),
      group_users: group_users,
    }
  end

  def assert_user_fabricator_parity(fabricator_name)
    group_counts_before = Group.where(automatic: true).pluck(:id, :user_count).to_h

    fast_user = nil
    fast_queries = track_sql_queries { fast_user = Fabricate(fabricator_name) }
    group_counts_after_fast = Group.where(automatic: true).pluck(:id, :user_count).to_h

    stock_user = with_fast_fabricator_disabled { Fabricate(fabricator_name) }
    group_counts_after_stock = Group.where(automatic: true).pluck(:id, :user_count).to_h

    expect(fast_queries.size).to eq(1) if described_class.installed?
    expect(user_parity_snapshot(fast_user)).to eq(user_parity_snapshot(stock_user))

    fast_delta =
      group_counts_after_fast.merge(group_counts_before) { |_id, after, before| after - before }
    stock_delta =
      group_counts_after_stock.merge(group_counts_after_fast) do |_id, after, before|
        after - before
      end
    expect(fast_delta).to eq(stock_delta)
  end

  describe "user fabricators parity" do
    it "matches stock Fabricate across all comparable columns and associations for :user" do
      assert_user_fabricator_parity(:user)
    end

    it "matches stock Fabricate for :admin and clears login hint on the fast path" do
      SiteSetting.has_login_hint = true
      SiteSetting.global_notice = "Welcome"

      queries = track_sql_queries { Fabricate(:admin) }

      expect(queries.size).to eq(1) if described_class.installed?
      expect(SiteSetting.has_login_hint).to eq(false)
      expect(SiteSetting.global_notice).to eq("")
      assert_user_fabricator_parity(:admin)
    end

    it "matches stock Fabricate for :moderator" do
      assert_user_fabricator_parity(:moderator)
    end

    it "matches stock Fabricate for :trust_level_0 through :trust_level_3" do
      assert_user_fabricator_parity(:trust_level_0)
      assert_user_fabricator_parity(:trust_level_1)
      assert_user_fabricator_parity(:trust_level_2)
      assert_user_fabricator_parity(:trust_level_3)
    end

    it "matches stock Fabricate for :trust_level_4" do
      assert_user_fabricator_parity(:trust_level_4)
    end

    it "matches stock Fabricate for :staged" do
      assert_user_fabricator_parity(:staged)
    end

    it "respects refresh_auto_groups: false on :moderator" do
      moderator = nil
      queries = track_sql_queries { moderator = Fabricate(:moderator, refresh_auto_groups: false) }

      expect(queries.size).to eq(1) if described_class.installed?
      expect(GroupUser.where(user_id: moderator.id)).to be_empty
    end

    it "shares Fabrication::Sequencer keys cleanly across alternating fast and stock calls" do
      sequencer = Fabrication::Sequencer.instance
      saved_sequences = sequencer.sequences.dup
      saved_blocks = sequencer.sequence_blocks.dup
      Fabrication::Sequencer.clear

      begin
        fast_admin = Fabricate(:admin)
        stock_admin = with_fast_fabricator_disabled { Fabricate(:admin) }
        fast_mod = Fabricate(:moderator)
        stock_mod = with_fast_fabricator_disabled { Fabricate(:moderator) }
        fast_tl4 = Fabricate(:trust_level_4)
        stock_tl4 = with_fast_fabricator_disabled { Fabricate(:trust_level_4) }

        users = [fast_admin, stock_admin, fast_mod, stock_mod, fast_tl4, stock_tl4]
        expect(users.map(&:username).uniq.size).to eq(6)
      ensure
        sequencer.sequences.replace(saved_sequences)
        sequencer.sequence_blocks.replace(saved_blocks)
      end
    end

    it "falls back for seen_before with explicit last_seen_at" do
      frozen = Time.zone.parse("2025-06-15 12:30:00 UTC")
      freeze_time(frozen) do
        user = Fabricate(:user, seen_before: true, last_seen_at: 1.hour.ago)
        expect(user.last_seen_at).to eq_time(frozen - 2.days)
      end
    end

    it "falls back for :admin with trust_level: nil" do
      admin = Fabricate(:admin, trust_level: nil)
      expect(admin.trust_level).to eq(TrustLevel[1])
    end

    it "falls back and raises RecordInvalid when generated email collides with normalized alias" do
      next_seq = Fabrication::Sequencer.instance.sequences["user_email"] || 0
      Fabricate(:user, email: "bruce#{next_seq}+tag@wayne.com")

      expect { Fabricate(:user) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "falls back and raises RecordInvalid on group name or null normalized_email collisions" do
      next_user_seq = Fabrication::Sequencer.instance.sequences["user_username"] || 0
      Fabricate(:group, name: "Bruce#{next_user_seq}")

      expect { Fabricate(:user) }.to raise_error(ActiveRecord::RecordInvalid)

      existing_user = Fabricate(:user)
      next_email_seq = Fabrication::Sequencer.instance.sequences["user_email"] || 0
      existing_user.primary_email.update_columns(
        email: "Bruce#{next_email_seq}@wayne.com",
        normalized_email: nil,
      )

      expect { Fabricate(:user) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "falls back and enforces max_new_accounts_per_registration_ip for :trust_level_0" do
      SiteSetting.max_new_accounts_per_registration_ip = 1
      sequencer = Fabrication::Sequencer.instance
      saved_ip = sequencer.sequences["user_ip_address"]

      begin
        sequencer.sequences["user_ip_address"] = 42
        Fabricate(:trust_level_0)
        sequencer.sequences["user_ip_address"] = 42

        expect { Fabricate(:trust_level_0) }.to raise_error(ActiveRecord::RecordInvalid)
      ensure
        if saved_ip.nil?
          sequencer.sequences.delete("user_ip_address")
        else
          sequencer.sequences["user_ip_address"] = saved_ip
        end
      end
    end
  end

  describe "category fabricator parity" do
    it "matches stock Fabricate across comparable columns, CategorySetting, and ignored_columns" do
      owner = Fabricate(:user)
      fast_category = nil
      fast_queries = nil
      expect do
        fast_queries = track_sql_queries { fast_category = Fabricate(:category, user: owner) }
      end.to change { Jobs::IndexCategoryForSearch.jobs.size }.by(1)
      expect(fast_category.skip_category_definition).to eq(true)

      stock_category = with_fast_fabricator_disabled { Fabricate(:category, user: owner) }

      expect(fast_queries.size).to eq(1) if described_class.installed?
      expect(fast_category.association(:user)).to be_loaded
      expect(fast_category.user).to eq(owner)
      Category.ignored_columns.each { |col| expect(fast_category.attributes).not_to have_key(col) }

      ignored_category_keys = %w[id name name_lower slug color position created_at updated_at]
      expect(comparable_attrs(fast_category, ignored_category_keys)).to eq(
        comparable_attrs(stock_category, ignored_category_keys),
      )

      ignored_setting_keys = %w[id category_id created_at updated_at]
      expect(comparable_attrs(fast_category.category_setting, ignored_setting_keys)).to eq(
        comparable_attrs(stock_category.category_setting, ignored_setting_keys),
      )
    end

    it "falls back when MessageBus.track_publish is active" do
      messages = MessageBus.track_publish("/categories") { Fabricate(:category) }

      expect(messages).not_to be_empty
    end

    it "falls back for explicit nil color, nil text_color, or non boolean sort_ascending" do
      expect { Fabricate(:category, color: nil) }.to raise_error(ActiveRecord::RecordInvalid)
      expect { Fabricate(:category, text_color: nil) }.to raise_error(ActiveRecord::RecordInvalid)

      category = Fabricate(:category, sort_ascending: "")
      expect(category.sort_ascending).to be_nil
    end
  end

  describe "topic fabricator parity" do
    it "matches stock Fabricate across comparable columns, category topic_count, and TopicUser" do
      author = Fabricate(:user)
      category = Fabricate(:category, user: author)

      fast_topic = nil
      fast_queries =
        track_sql_queries { fast_topic = Fabricate(:topic, user: author, category: category) }
      count_after_fast = category.reload.topic_count

      stock_topic =
        with_fast_fabricator_disabled { Fabricate(:topic, user: author, category: category) }
      count_after_stock = category.reload.topic_count

      expect(fast_queries.size).to eq(1) if described_class.installed?
      expect(fast_topic.association(:user)).to be_loaded
      expect(fast_topic.association(:category)).to be_loaded
      expect(fast_topic.user).to eq(author)
      expect(fast_topic.category).to eq(category)
      expect(count_after_fast).to eq(1)
      expect(count_after_stock).to eq(2)
      expect(TopicUser.where(topic_id: fast_topic.id).count).to eq(
        TopicUser.where(topic_id: stock_topic.id).count,
      )

      ignored_topic_keys = %w[id title fancy_title slug bumped_at created_at updated_at]
      expect(comparable_attrs(fast_topic, ignored_topic_keys)).to eq(
        comparable_attrs(stock_topic, ignored_topic_keys),
      )
      expect(fast_topic.read_attribute(:slug)).to eq(Slug.for(fast_topic.title))
    end

    it "falls back when Topic.update_featured_topics is true or nil" do
      author = Fabricate(:user)
      category = Fabricate(:category, user: author)

      Topic.update_featured_topics = true
      topic_when_true = nil
      queries_when_true =
        track_sql_queries { topic_when_true = Fabricate(:topic, user: author, category: category) }
      expect(queries_when_true.size).to be > 1
      expect(
        CategoryFeaturedTopic.where(category_id: category.id, topic_id: topic_when_true.id),
      ).to exist

      Topic.update_featured_topics = nil
      queries_when_nil = track_sql_queries { Fabricate(:topic, user: author, category: category) }
      expect(queries_when_nil.size).to be > 1
    end

    it "falls back for explicit archetype: nil and unpersisted associations" do
      expect { Fabricate(:topic, archetype: nil) }.to raise_error(ActiveRecord::RecordInvalid)

      unpersisted_user = Fabricate.build(:user, id: 987_654)
      queries = track_sql_queries { Fabricate(:topic, user: unpersisted_user) }
      expect(queries.size).to be > 1
      expect(unpersisted_user).to be_persisted
    end
  end

  describe "post fabricator parity" do
    it "matches stock Fabricate across comparable columns, topic counters, and user_stat" do
      fast_author = Fabricate(:user)
      fast_topic = Fabricate(:topic, user: fast_author)
      stock_author = with_fast_fabricator_disabled { Fabricate(:user) }
      stock_topic = with_fast_fabricator_disabled { Fabricate(:topic, user: stock_author) }

      first_fast = nil
      fast_queries =
        track_sql_queries { first_fast = Fabricate(:post, user: fast_author, topic: fast_topic) }
      second_fast = Fabricate(:post, user: fast_author, topic: fast_topic)

      first_stock =
        with_fast_fabricator_disabled { Fabricate(:post, user: stock_author, topic: stock_topic) }
      second_stock =
        with_fast_fabricator_disabled { Fabricate(:post, user: stock_author, topic: stock_topic) }

      expect(fast_queries.size).to eq(1) if described_class.installed?
      expect(first_fast.association(:user)).to be_loaded
      expect(first_fast.association(:topic)).to be_loaded

      ignored_post_keys = %w[
        id
        user_id
        topic_id
        last_editor_id
        baked_at
        last_version_at
        created_at
        updated_at
      ]
      expect(comparable_attrs(first_fast, ignored_post_keys)).to eq(
        comparable_attrs(first_stock, ignored_post_keys),
      )
      expect(comparable_attrs(second_fast, ignored_post_keys)).to eq(
        comparable_attrs(second_stock, ignored_post_keys),
      )

      topic_counter_keys = %w[posts_count highest_post_number highest_staff_post_number]
      expect(fast_topic.reload.attributes.slice(*topic_counter_keys)).to eq(
        stock_topic.reload.attributes.slice(*topic_counter_keys),
      )
      expect(fast_author.user_stat.reload.attributes.slice("topic_count", "post_count")).to eq(
        stock_author.user_stat.reload.attributes.slice("topic_count", "post_count"),
      )
    end

    it "updates a retained user_stat reference when fabricating a post" do
      author = Fabricate(:user)
      topic = Fabricate(:topic, user: author)
      stat = author.user_stat
      expect(stat.topic_count).to eq(0)

      Fabricate(:post, user: author, topic: topic)

      expect(stat.topic_count).to eq(1)
    end

    it "increments user_stat for deleted posts and posts on deleted topics" do
      author = Fabricate(:user)
      topic = Fabricate(:topic, user: author)
      stat = author.user_stat

      Fabricate(:post, user: author, topic: topic, deleted_at: 1.day.ago)
      expect(stat.topic_count).to eq(1)

      other_author = Fabricate(:user)
      deleted_topic = Fabricate(:topic, user: other_author, deleted_at: 1.day.ago)
      Fabricate(:post, user: other_author, topic: deleted_topic)
      expect(other_author.user_stat.reload.topic_count).to eq(1)
    end

    it "does not leak an orphan User when falling back on a private message topic" do
      pm_topic = Fabricate(:private_message_topic)

      expect { Fabricate(:post, topic: pm_topic) }.to change { User.count }.by(1)
    end

    it "does not persist User or Topic when calling Fabricate.build(:post)" do
      expect { Fabricate.build(:post) }.not_to change { [User.count, Topic.count, Post.count] }
    end
  end

  describe "timestamp and query cache parity" do
    it "keeps now columns at current time when created_at is backdated" do
      frozen = Time.zone.parse("2025-06-15 12:30:00 UTC")
      backdated = frozen - 5.days

      freeze_time(frozen) do
        user = Fabricate(:user, created_at: backdated, refresh_auto_groups: true)
        category = Fabricate(:category, user: user, created_at: backdated)
        topic = Fabricate(:topic, user: user, category: category, created_at: backdated)
        post = Fabricate(:post, user: user, topic: topic, created_at: backdated)

        expect(user.created_at).to eq_time(backdated)
        expect(user.updated_at).to eq_time(frozen)
        expect(user.primary_email.created_at).to eq_time(frozen)
        expect(user.user_stat.new_since).to eq_time(frozen)
        expect(user.group_users.first.created_at).to eq_time(frozen)

        expect(category.created_at).to eq_time(backdated)
        expect(category.updated_at).to eq_time(frozen)
        expect(category.category_setting.created_at).to eq_time(frozen)

        expect(topic.created_at).to eq_time(backdated)
        expect(topic.updated_at).to eq_time(frozen)
        expect(topic.bumped_at).to eq_time(frozen)

        expect(post.created_at).to eq_time(backdated)
        expect(post.updated_at).to eq_time(frozen)
        expect(post.baked_at).to eq_time(frozen)
        expect(post.last_version_at).to eq_time(frozen)
      end
    end

    it "matches stock first_unread_at and first_unread_pm_at under freeze_time in a transaction" do
      frozen = Time.zone.parse("2025-06-15 12:30:00 UTC")

      freeze_time(frozen) do
        fast_user = Fabricate(:user)
        stock_user = with_fast_fabricator_disabled { Fabricate(:user) }

        expect(fast_user.user_stat.first_unread_at).to eq_time(stock_user.user_stat.first_unread_at)
        expect(fast_user.user_stat.first_unread_pm_at).to eq_time(
          stock_user.user_stat.first_unread_pm_at,
        )
      end
    end

    it "respects freeze_time for default timestamps and seen_before" do
      frozen = Time.zone.parse("2025-06-15 12:30:00 UTC")

      freeze_time(frozen) do
        user = Fabricate(:user, seen_before: true)
        category = Fabricate(:category, user: user)
        topic = Fabricate(:topic, user: user, category: category)
        post = Fabricate(:post, user: user, topic: topic)

        expect(user.created_at).to eq_time(frozen)
        expect(user.last_seen_at).to eq_time(frozen - 2.days)
        expect(user.user_stat.new_since).to eq_time(frozen)
        expect(category.created_at).to eq_time(frozen)
        expect(topic.bumped_at).to eq_time(frozen)
        expect(post.baked_at).to eq_time(frozen)
      end
    end

    it "clears ActiveRecord query cache on fast inserts" do
      ActiveRecord::Base.cache do
        initial_users = User.count
        user = Fabricate(:user)
        expect(User.count).to eq(initial_users + 1)

        initial_categories = Category.count
        category = Fabricate(:category, user: user)
        expect(Category.count).to eq(initial_categories + 1)

        initial_topics = Topic.count
        topic = Fabricate(:topic, user: user, category: category)
        expect(Topic.count).to eq(initial_topics + 1)

        initial_posts = Post.count
        Fabricate(:post, user: user, topic: topic)
        expect(Post.count).to eq(initial_posts + 1)
      end
    end
  end

  describe "fallback guards, settings, and probes" do
    it "matches at least one real SiteSetting for every unsafe setting alternation" do
      all_settings = SiteSetting.defaults.all.keys.map(&:to_s) | ["default_locale"]

      [
        described_class::USER_UNSAFE_SETTINGS_RE,
        described_class::TOPIC_UNSAFE_SETTINGS_RE,
        described_class::CATEGORY_UNSAFE_SETTINGS_RE,
      ].each do |regex|
        body = regex.source.match(/\\A\(\?:(.*)\)/m)[1]
        alternations = body.split("|").map(&:strip).reject(&:empty?)
        alternations.each do |prefix|
          pattern = /\A#{prefix}/
          expect(all_settings.any? { |setting| pattern.match?(setting) }).to eq(true),
          "Expected #{prefix.inspect} to match at least one SiteSetting"
        end
      end
    end

    it "falls back for custom overrides, blocks, and non boolean values" do
      custom_queries = track_sql_queries { Fabricate(:user, password: "custompassword123") }
      block_queries = track_sql_queries { Fabricate(:user) { name "Block Name" } }
      coerced_user = Fabricate(:user, active: "false")

      expect(custom_queries.size).to be > 1
      expect(block_queries.size).to be > 1
      expect(coerced_user.active).to eq(false)
    end

    it "falls back on unsafe SiteSetting changes" do
      SiteSetting.allow_uncategorized_topics = false
      expect { Fabricate(:topic) }.to raise_error(ActiveRecord::RecordInvalid)

      SiteSetting.allow_uncategorized_topics = true
      SiteSetting.allowed_email_domains = "example.com"
      expect { Fabricate(:user) }.to raise_error(ActiveRecord::RecordInvalid)

      SiteSetting.allowed_email_domains = ""
      SiteSetting.min_password_length = 20
      expect { Fabricate(:user) }.to raise_error(ActiveRecord::RecordInvalid)

      SiteSetting.min_password_length = 10
      SiteSetting.default_locale = "ja"
      queries = track_sql_queries { Fabricate(:category) }
      expect(queries.size).to be > 1
    end

    it "raises RecordInvalid for short custom topic titles" do
      expect { Fabricate(:topic, title: "ABC") }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it "raises RecordInvalid for duplicate normalized emails" do
      Fabricate(:user, email: "alice@gmail.com")

      expect { Fabricate(:user, email: "a.lice+tag@gmail.com") }.to raise_error(
        ActiveRecord::RecordInvalid,
      )
    end

    it "produces empty slug for numeric category names" do
      category = Fabricate(:category, name: "123")

      expect(category.slug).to eq("")
    end

    it "falls back when category has auto_close_hours via category or category_id" do
      category = Fabricate(:category, auto_close_hours: 24)

      topic_by_object = Fabricate(:topic, category: category)
      topic_by_id = Fabricate(:topic, category_id: category.id)

      expect(topic_by_object.public_topic_timer).to be_present
      expect(topic_by_id.public_topic_timer).to be_present
    end

    it "marks dirty when save_custom_fields writes custom fields on a category" do
      owner = Fabricate(:user)
      category = Fabricate(:category, user: owner)
      category.custom_fields["x"] = "1"
      category.save_custom_fields

      queries = track_sql_queries { Fabricate(:category, user: owner) }
      expect(queries.size).to be > 1
    end

    it "falls back when RateLimiter is enabled" do
      author = Fabricate(:user)
      topic = Fabricate(:topic, user: author)
      RateLimiter.enable

      begin
        topic_queries = track_sql_queries { Fabricate(:topic, user: author) }
        post_queries = track_sql_queries { Fabricate(:post, user: author, topic: topic) }

        expect(topic_queries.size).to be > 1
        expect(post_queries.size).to be > 1
      ensure
        RateLimiter.disable
      end
    end

    it "fires :user_added_to_group listeners when fabricating users with auto groups" do
      added_group_ids = []
      handler = Proc.new { |_user, group| added_group_ids << group.id }
      DiscourseEvent.on(:user_added_to_group, &handler)

      begin
        Fabricate(:user, trust_level: 2)
      ensure
        DiscourseEvent.off(:user_added_to_group, &handler)
      end

      expect(added_group_ids).to include(Group::AUTO_GROUPS[:trust_level_2])
    end

    it "falls back when DiscourseEvent.track_events is active" do
      events = DiscourseEvent.track_events(:user_created) { Fabricate(:user) }

      expect(events.size).to eq(1)
    end

    it "falls back when a dynamic create or before_validation callback is added" do
      called = 0
      create_cb = lambda { |_user| called += 1 }
      User.set_callback(:create, :after, create_cb)
      begin
        Fabricate(:user)
        expect(called).to eq(1)
      ensure
        User.skip_callback(:create, :after, create_cb)
      end

      validated = 0
      validation_cb = lambda { |_user| validated += 1 }
      User.set_callback(:validation, :before, validation_cb)
      begin
        Fabricate(:user)
        expect(validated).to eq(1)
      ensure
        User.skip_callback(:validation, :before, validation_cb)
      end

      pwd_called = 0
      pwd_cb = lambda { |_pwd| pwd_called += 1 }
      UserPassword.set_callback(:create, :after, pwd_cb)
      begin
        Fabricate(:user)
        expect(pwd_called).to eq(1)
      ensure
        UserPassword.skip_callback(:create, :after, pwd_cb)
      end

      opt_updated = 0
      opt_cb = lambda { |_opt| opt_updated += 1 }
      UserOption.set_callback(:update, :after, opt_cb)
      begin
        Fabricate(:user)
        expect(opt_updated).to eq(1)
      ensure
        UserOption.skip_callback(:update, :after, opt_cb)
      end

      queries_after = track_sql_queries { Fabricate(:user) }
      expect(queries_after.size).to eq(1) if described_class.installed?
    end

    it "falls back when a registered guard returns false" do
      guard = described_class.register_guard(:user) { false }

      begin
        queries = track_sql_queries { Fabricate(:user) }
        expect(queries.size).to be > 1
      ensure
        described_class.unregister_guard(:user, guard)
      end

      queries_after = track_sql_queries { Fabricate(:user) }
      expect(queries_after.size).to eq(1) if described_class.installed?
    end

    it "respects FAST_FABRICATOR=0 opt-out" do
      queries = with_fast_fabricator_disabled { track_sql_queries { Fabricate(:user) } }

      expect(queries.size).to be > 1
    end

    it "passes probe_kind_parity! for all 4 kinds and fails on extra table writes or jobs" do
      next unless described_class.installed?

      expect(described_class.probe_kind_parity!(:user)).to eq(true)
      expect(described_class.probe_kind_parity!(:topic)).to eq(true)
      expect(described_class.probe_kind_parity!(:post)).to eq(true)
      expect(described_class.probe_kind_parity!(:category)).to eq(true)

      write_handler = ->(user) do
        UserHistory.create!(action: UserHistory.actions[:custom], acting_user_id: user.id)
      end
      DiscourseEvent.on(:user_created, &write_handler)
      begin
        expect(described_class.probe_kind_parity!(:user)).to eq(false)
      ensure
        DiscourseEvent.off(:user_created, &write_handler)
      end

      job_handler = ->(user) { Jobs.enqueue(:notify_mailing_list_subscribers, post_id: user.id) }
      DiscourseEvent.on(:user_created, &job_handler)
      begin
        expect(described_class.probe_kind_parity!(:user)).to eq(false)
      ensure
        DiscourseEvent.off(:user_created, &job_handler)
      end

      db_commit_handler = ->(user) do
        DB.after_commit { Jobs.enqueue(:notify_mailing_list_subscribers, post_id: user.id) }
      end
      DiscourseEvent.on(:user_created, &db_commit_handler)
      begin
        expect(described_class.probe_kind_parity!(:user)).to eq(false)
      ensure
        DiscourseEvent.off(:user_created, &db_commit_handler)
      end

      child_commit_cb = ->(option) do
        Jobs.enqueue(:notify_mailing_list_subscribers, post_id: option.user_id)
      end
      UserOption.set_callback(
        :commit,
        :after,
        child_commit_cb,
        if: -> { transaction_include_any_action?([:create]) },
      )
      begin
        expect(described_class.probe_kind_parity!(:user)).to eq(false)
      ensure
        UserOption.skip_callback(:commit, :after, child_commit_cb)
      end

      dup_job_handler = ->(category) do
        Jobs.enqueue(:index_category_for_search, category_id: category.id, force: true)
      end
      DiscourseEvent.on(:category_created, &dup_job_handler)
      begin
        expect(described_class.probe_kind_parity!(:category)).to eq(false)
      ensure
        DiscourseEvent.off(:category_created, &dup_job_handler)
      end

      seen_update_cb = ->(user) { Jobs.enqueue(:notify_mailing_list_subscribers, post_id: user.id) }
      User.set_callback(:update, :after, seen_update_cb)
      begin
        expect(described_class.probe_kind_parity!(:user)).to eq(false)
      ensure
        User.skip_callback(:update, :after, seen_update_cb)
      end
    end

    it "falls back inside specs matching a probed plugin directory" do
      owner = Fabricate(:user)
      spec_dir = File.dirname(__FILE__)
      described_class.register_probed_plugin_dir(:user, spec_dir)

      begin
        user_queries = track_sql_queries { Fabricate(:user) }
        category_queries = track_sql_queries { Fabricate(:category, user: owner) }

        expect(user_queries.size).to be > 1
        expect(category_queries.size).to eq(1) if described_class.installed?
      ensure
        described_class.unregister_probed_plugin_dir(:user, spec_dir)
      end

      queries_after = track_sql_queries { Fabricate(:user) }
      expect(queries_after.size).to eq(1) if described_class.installed?
    end
  end

  describe "group scoped dirty flags", order: :defined do
    context "when a WatchedWord is fabricated in before(:all)", order: :defined do
      fab!(:watched_word)

      context "when inside only the outer WatchedWord group" do
        it "falls back for user while keeping category fast" do
          user_queries = track_sql_queries { Fabricate(:user) }
          owner = Fabricate(:user)
          category_queries = track_sql_queries { Fabricate(:category, user: owner) }

          expect(user_queries.size).to be > 1
          expect(category_queries.size).to eq(1) if described_class.installed?
        end

        it "still falls back for user in subsequent examples" do
          queries = track_sql_queries { Fabricate(:user) }
          expect(queries.size).to be > 1
        end
      end

      context "with a nested WebHook in before(:all)" do
        fab!(:web_hook)

        it "falls back for both user and category" do
          owner = Fabricate(:user)
          category_queries = track_sql_queries { Fabricate(:category, user: owner) }
          user_queries = track_sql_queries { Fabricate(:user) }

          expect(user_queries.size).to be > 1
          expect(category_queries.size).to be > 1
        end
      end

      context "after nested WebHook group finishes" do
        it "clears the inner WebHook dirty flag while retaining the outer WatchedWord flag" do
          owner = Fabricate(:user)
          category_queries = track_sql_queries { Fabricate(:category, user: owner) }
          user_queries = track_sql_queries { Fabricate(:user) }

          expect(user_queries.size).to be > 1
          expect(category_queries.size).to eq(1) if described_class.installed?
        end
      end
    end

    context "when a category with auto_close_hours is fabricated in before(:all)" do
      fab!(:auto_close_category) { Fabricate(:category, auto_close_hours: 24) }

      it "falls back for category_id topics across examples" do
        topic = Fabricate(:topic, category_id: auto_close_category.id)
        expect(topic.public_topic_timer).to be_present
      end

      it "continues to fall back in subsequent examples" do
        topic = Fabricate(:topic, category_id: auto_close_category.id)
        expect(topic.public_topic_timer).to be_present
      end
    end

    context "after dirty before(:all) groups finish" do
      it "uses the fast path again" do
        queries = track_sql_queries { Fabricate(:user) }
        expect(queries.size).to eq(1) if described_class.installed?
      end
    end
  end
end
