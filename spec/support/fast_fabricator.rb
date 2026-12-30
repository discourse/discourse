# frozen_string_literal: true

require "digest"
require "securerandom"

module FastFabricator
  DEFAULT_USER_SPEC = {
    name: "Bruce Wayne",
    user_prefix: "bruce",
    email_domain: "wayne.com",
    admin: false,
    moderator: false,
    trust_level: 1,
    trust_level_transient: nil,
    active: true,
    staged: false,
    refresh_auto_groups: false,
  }.freeze

  USER_FABRICATORS = {
    user: DEFAULT_USER_SPEC,
    admin:
      DEFAULT_USER_SPEC.merge(
        name: "Anne Admin",
        user_prefix: "anne",
        email_domain: "discourse.org",
        admin: true,
        trust_level: 4,
        trust_level_transient: 4,
        refresh_auto_groups: true,
      ),
    moderator:
      DEFAULT_USER_SPEC.merge(
        name: nil,
        user_prefix: "moderator",
        email_domain: "discourse.org",
        moderator: true,
        refresh_auto_groups: true,
      ),
    trust_level_0: DEFAULT_USER_SPEC.merge(trust_level: 0, trust_level_transient: 0),
    trust_level_1: DEFAULT_USER_SPEC.merge(trust_level: 1, trust_level_transient: 1),
    trust_level_2: DEFAULT_USER_SPEC.merge(trust_level: 2, trust_level_transient: 2),
    trust_level_3: DEFAULT_USER_SPEC.merge(trust_level: 3, trust_level_transient: 3),
    trust_level_4:
      DEFAULT_USER_SPEC.merge(
        name: "Leader McElderson",
        user_prefix: "tl4",
        email_domain: "elderfun.com",
        trust_level: 4,
        trust_level_transient: 4,
      ),
    staged: DEFAULT_USER_SPEC.merge(staged: true),
  }.freeze

  USER_SAFE_KEYS = %i[
    trust_level
    active
    approved
    admin
    moderator
    staged
    refresh_auto_groups
    title
    last_seen_at
    previous_visit_at
    seen_before
    timezone
    composition_mode
    suspended_at
    suspended_till
    silenced_till
    last_posted_at
    created_at
    updated_at
    first_seen_at
  ].to_set.freeze

  USER_BOOLEAN_KEYS = %i[
    active
    approved
    admin
    moderator
    staged
    seen_before
    refresh_auto_groups
  ].freeze

  USER_UNSAFE_SETTINGS_RE =
    /
    \A(?:
      default_|
      must_approve_users|
      auto_approve_email_domains|
      automatically_download_gravatars|
      min_username_length|
      max_username_length|
      reserved_usernames|
      unicode_usernames|
      allowed_email_domains|
      blocked_email_domains|
      invite_only|
      selectable_avatars|
      enable_names|
      full_name_requirement|
      min_password_length|
      min_admin_password_length
    )
  /x

  TOPIC_SAFE_KEYS = %i[
    user
    category
    category_id
    views
    closed
    archived
    visible
    bumped_at
    created_at
    updated_at
    last_posted_at
    pinned_at
    pinned_globally
    pinned_until
    archetype
    subtype
    deleted_at
  ].to_set.freeze

  TOPIC_BOOLEAN_KEYS = %i[closed archived visible pinned_globally].freeze

  TOPIC_UNSAFE_SETTINGS_RE =
    /
    \A(?:
      title_|
      duplicate_topic_titles|
      allow_duplicate_topic_titles|
      min_topic_title_length|
      max_topic_title_length|
      default_categories_|
      allow_uncategorized_topics|
      slug_generation_method|
      topic_featured_link_enabled|
      default_locale
    )
  /x

  POST_SAFE_KEYS = %i[
    user
    topic
    cooked
    post_type
    created_at
    updated_at
    hidden
    wiki
    via_email
    like_count
    reads
    percent_rank
    cook_content
    skip_post_validation
  ].to_set.freeze

  POST_BOOLEAN_KEYS = %i[hidden wiki via_email cook_content skip_post_validation].freeze

  CATEGORY_SAFE_KEYS = %i[
    color
    text_color
    user
    parent_category_id
    parent_category
    read_restricted
    position
    skip_category_definition
    topic_count
    post_count
    allow_badges
    all_topics_wiki
    default_view
    sort_order
    sort_ascending
    show_subcategory_list
    minimum_required_tags
    created_at
    updated_at
  ].to_set.freeze

  CATEGORY_BOOLEAN_KEYS = %i[
    read_restricted
    skip_category_definition
    allow_badges
    all_topics_wiki
    show_subcategory_list
  ].freeze

  CATEGORY_UNSAFE_SETTINGS_RE =
    /
    \A(?:
      slug_generation_method|
      max_category_nesting|
      allow_uncategorized_topics|
      uncategorized_category_id|
      default_locale
    )
  /x

  EXPECTED_WRITE_TABLES = {
    user: %w[
      users
      user_emails
      user_passwords
      email_tokens
      user_stats
      user_options
      user_profiles
      user_avatars
      group_users
      groups
      topic_users
    ].to_set.freeze,
    topic: %w[topics categories].to_set.freeze,
    post: %w[posts topics user_stats].to_set.freeze,
    category: %w[categories category_settings].to_set.freeze,
  }.freeze

  USER_SEQUENCE_KEYS = %w[user_username user_email user_ip_address user_name].freeze

  PROBE_IGNORED_ATTRS = {
    user: %w[
      id
      username
      username_lower
      ip_address
      last_seen_at
      previous_visit_at
      created_at
      updated_at
    ].freeze,
    topic: %w[id title fancy_title slug bumped_at created_at updated_at].freeze,
    post: %w[
      id
      user_id
      topic_id
      last_editor_id
      post_number
      sort_order
      baked_at
      last_version_at
      created_at
      updated_at
    ].freeze,
    category: %w[id name name_lower slug color position created_at updated_at].freeze,
  }.freeze

  CUSTOM_FIELD_DIRTY_KINDS = {
    "Category" => %i[category topic post user_auto_groups].freeze,
    "Topic" => %i[topic post].freeze,
    "Group" => %i[user_auto_groups].freeze,
    "User" => %i[user].freeze,
    "Post" => %i[post].freeze,
  }.freeze

  WRITE_TABLE_RE =
    /
    (?:\bINSERT\s+INTO|\bDELETE\s+FROM)\s+(?:ONLY\s+)?"?([a-z_][a-z0-9_]*)"?
    |
    \bUPDATE\s+(?:ONLY\s+)?"?([a-z_][a-z0-9_]*)"?\s+(?:(?:AS\s+)?[a-z_][a-z0-9_]*\s+)?SET\b
  /ix

  HEX_COLOR_RE = /\A(?:\h{6}|\h{3})\z/
  BASELINE_EVENTS = %i[user_created user_added_to_group category_created].freeze

  module FabricateInterceptor
    def create(name, overrides = {}, &block)
      fast = FastFabricator.fast_create(name, overrides: overrides, has_block: !block.nil?)
      return fast if fast

      super
    end
  end

  module GroupLifecycleListener
    def self.example_group_started(notification)
      file_path = notification.group.metadata[:absolute_file_path] || notification.group.file_path
      FastFabricator.enter_group!(file_path: file_path)
    end

    def self.example_group_finished(_notification)
      FastFabricator.leave_group!
    end
  end

  module JobsProbeInterceptor
    def enqueue(job, opts = {})
      FastFabricator.record_probe_job(job)
      super
    end

    def enqueue_in(secs, job_name, opts = {})
      FastFabricator.record_probe_job(job_name)
      super
    end

    def enqueue_at(datetime, job_name, opts = {})
      FastFabricator.record_probe_job(job_name)
      super
    end
  end

  module DbAfterCommitProbeInterceptor
    def after_commit(&block)
      if FastFabricator.capturing_probe_after_commit?
        return FastFabricator.record_probe_after_commit(block)
      end

      super
    end
  end

  module CustomFieldsDirtyTracker
    def on_custom_fields_change
      FastFabricator.mark_custom_fields_dirty(self.class)
      super
    end
  end

  module GroupBatchSetDirtyTracker
    def batch_set(...)
      FastFabricator.mark_dirty(:user_auto_groups)
      super
    end
  end

  @installed = false
  @suite_ready = false
  @probing = false
  @bypass_fast = false
  @probe_enqueued_jobs = nil
  @probe_after_commit_blocks = nil
  @probe_fast_inserts = 0
  @in_example = false
  @current_example_file = nil
  @group_dirty_stack = []
  @group_file_stack = []
  @example_dirty = Set.new
  @dirty_models = []
  @allowed_plugins = Hash.new { |hash, key| hash[key] = Set.new }
  @allowed_plugin_tables = Hash.new { |hash, key| hash[key] = Set.new }
  @boot_enabled_plugin_dirs = Hash.new { |hash, key| hash[key] = Set.new }
  @probed_plugin_dirs = Hash.new { |hash, key| hash[key] = Set.new }
  @blocked_kinds = Set.new
  @guards = Hash.new { |hash, key| hash[key] = [] }
  @baseline_callbacks = {}
  @baseline_events = {}
  @plugin_settings = { user: [], topic: [], post: [], category: [] }

  class << self
    def installed?
      @installed
    end

    def allow_plugin(plugin_name, kinds:, expected_tables: [])
      name = plugin_name.to_s
      tables = Array(expected_tables).map(&:to_s)
      Array(kinds).each do |kind|
        sym = kind.to_sym
        @allowed_plugins[sym] << name
        @allowed_plugin_tables[sym].merge(tables) unless tables.empty?
      end
    end

    def register_probed_plugin_dir(kind, dir)
      dir_variants(dir).each { |variant| @probed_plugin_dirs[kind.to_sym] << variant }
    end

    def unregister_probed_plugin_dir(kind, dir)
      dir_variants(dir).each { |variant| @probed_plugin_dirs[kind.to_sym].delete(variant) }
    end

    def register_dirty_model(klass, kinds:, &condition)
      entry = { klass: klass, kinds: Array(kinds).map(&:to_sym), condition: condition }
      @dirty_models << entry
      attach_dirty_hook(entry) if @installed
      entry
    end

    def register_guard(kind, &block)
      @guards[kind.to_sym] << block
      block
    end

    def unregister_guard(kind, guard)
      @guards[kind.to_sym].delete(guard)
    end

    def mark_dirty(kind)
      flag = kind.to_sym
      if @in_example
        @example_dirty << flag
      elsif (group_frame = @group_dirty_stack.last)
        group_frame << flag
      end
    end

    def mark_custom_fields_dirty(klass)
      kinds = CUSTOM_FIELD_DIRTY_KINDS[klass.name]
      return unless kinds

      kinds.each { |kind| mark_dirty(kind) }
    end

    def record_probe_job(job)
      return unless @probe_enqueued_jobs

      name = job.is_a?(Class) ? job.name.demodulize.underscore.to_sym : job.to_sym
      @probe_enqueued_jobs << name
    end

    def capturing_probe_after_commit?
      !@probe_after_commit_blocks.nil?
    end

    def record_probe_after_commit(block)
      @probe_after_commit_blocks << block if block
    end

    def enter_group!(file_path: nil)
      ensure_suite_ready!
      @group_dirty_stack << Set.new
      @group_file_stack << (file_path ? canonical_path(file_path) : nil)
    end

    def leave_group!
      @group_dirty_stack.pop
      @group_file_stack.pop
    end

    def enter_example!(file_path: nil)
      @in_example = true
      @current_example_file = file_path ? canonical_path(file_path) : nil
      @example_dirty.clear
    end

    def leave_example!
      @in_example = false
      @current_example_file = nil
      @example_dirty.clear
    end

    def install!
      return if @installed

      register_core_dirty_models!
      @dirty_models.each { |entry| attach_dirty_hook(entry) }
      install_method_hooks!
      @installed = true

      discover_plugin_settings!
      record_baselines!

      RSpec.configuration.reporter.register_listener(
        GroupLifecycleListener,
        :example_group_started,
        :example_group_finished,
      )
      Fabricate.singleton_class.prepend(FabricateInterceptor)
    end

    def probe_kind_parity!(kind)
      variants = kind == :user ? %i[user user_seen_before admin] : [kind]
      variants.all? { |variant| probe_variant_parity!(kind, variant: variant) }
    end

    def fast_create(name, overrides:, has_block:)
      overrides = {} if overrides.nil?
      return nil if has_block || !overrides.is_a?(Hash) || !globally_safe?
      unless Fabrication.manager.build_stack.empty? && Fabrication.manager.to_params_stack.empty?
        return nil
      end

      sym = name.to_sym
      if USER_FABRICATORS.key?(sym)
        fast_create_user(sym, overrides: overrides)
      elsif sym == :topic
        fast_create_topic(overrides)
      elsif sym == :post
        fast_create_post(overrides)
      elsif sym == :category
        fast_create_category(overrides)
      end
    end

    private

    def normalize_dir(dir)
      expanded = File.expand_path(dir)
      expanded.end_with?("/") ? expanded : "#{expanded}/"
    end

    def canonical_path(path)
      File.realpath(path)
    rescue Errno::ENOENT
      File.expand_path(path)
    end

    def dir_variants(dir)
      variants = [normalize_dir(dir)]
      real = canonical_path(dir)
      real_dir = real.end_with?("/") ? real : "#{real}/"
      variants << real_dir if variants.exclude?(real_dir)
      variants
    end

    def dirty?(kind)
      @example_dirty.include?(kind) || @group_dirty_stack.any? { |frame| frame.include?(kind) }
    end

    def globally_safe?
      return false if @bypass_fast || ENV["FAST_FABRICATOR"] == "0"
      return false unless SearchIndexer.instance_variable_get(:@disabled)
      return false unless BadgeGranter.instance_variable_get(:@queue_disabled)
      return false unless RateLimiter.disabled?
      return false if DiscourseEvent.instance_variable_get(:@events_trigger)
      return false if dirty?(:all)

      true
    end

    def in_probed_plugin_spec?(kind)
      dirs = @probed_plugin_dirs[kind]
      return false if dirs.empty?

      paths = [@current_example_file, *@group_file_stack].compact
      return false if paths.empty?

      paths.any? { |path| dirs.any? { |dir| path.start_with?(dir) } }
    end

    def guards_pass?(kind)
      return true if @probing

      !@blocked_kinds.include?(kind) && !in_probed_plugin_spec?(kind) && @guards[kind].all?(&:call)
    end

    def callback_snapshot(klass)
      [
        klass._create_callbacks.instance_variable_get(:@chain).map(&:object_id),
        klass._update_callbacks.instance_variable_get(:@chain).map(&:object_id),
        klass._save_callbacks.instance_variable_get(:@chain).map(&:object_id),
        klass._commit_callbacks.instance_variable_get(:@chain).map(&:object_id),
        klass._validate_callbacks.instance_variable_get(:@chain).map(&:object_id),
        klass._validation_callbacks.instance_variable_get(:@chain).map(&:object_id),
      ]
    end

    def callbacks_unchanged?(*klasses)
      return true if @probing

      klasses.all? do |klass|
        baseline = (@baseline_callbacks[klass] ||= callback_snapshot(klass))
        callback_snapshot(klass) == baseline
      end
    end

    def events_unchanged?(*event_names)
      return true if @probing

      event_names.all? do |event_name|
        baseline = @baseline_events[event_name]
        baseline.nil? || (DiscourseEvent.events[event_name]&.size || 0) == baseline
      end
    end

    def any_plugin_setting_enabled?(kind)
      return false if @probing

      settings = @plugin_settings[kind]
      return false if settings.empty?

      settings.any? { |setting| SiteSetting.public_send(setting) }
    end

    def unsafe_site_setting_modified?(pattern)
      modified_unsafe =
        SiteSetting.modified.any? do |key, _|
          next false unless pattern.match?(key.to_s)

          if TestLocalProcessProvider::TEST_OVERRIDES.key?(key)
            SiteSetting.public_send(key) != TestLocalProcessProvider::TEST_OVERRIDES[key]
          else
            true
          end
        end
      return true if modified_unsafe

      TestLocalProcessProvider::TEST_OVERRIDES.any? do |key, override_val|
        pattern.match?(key.to_s) && SiteSetting.public_send(key) != override_val
      end
    end

    def valid_booleans?(opts, keys)
      keys.all? { |key| !opts.key?(key) || opts[key] == true || opts[key] == false }
    end

    def valid_integers?(opts, keys)
      keys.all? { |key| !opts.key?(key) || opts[key].is_a?(Integer) }
    end

    def exec_fast_insert(conn, sql)
      conn.clear_query_cache
      result = conn.exec_query(sql)
      @probe_fast_inserts += 1 if @probing && result.any?
      result
    end

    def instantiate_record(klass, row)
      attributes = klass.ignored_columns.empty? ? row : row.except(*klass.ignored_columns)
      klass.instantiate(attributes)
    end

    def ensure_default_password!
      return if @default_password_hash

      salt = SecureRandom.hex(16)
      iterations = Rails.configuration.pbkdf2_iterations
      @default_password_salt = salt
      @default_password_algo = "$pbkdf2-sha256$i=#{iterations},l=32$"
      @default_password_hash = Pbkdf2.hash_password("myawesomepassword", salt, iterations, "sha256")
    end

    def user_tracked_models
      [User, UserEmail, UserPassword, UserOption, UserProfile, UserStat, UserAvatar, EmailToken]
    end

    def category_tracked_models
      [Category, CategorySetting]
    end

    def snapshot_user_sequences
      sequences = Fabrication::Sequencer.instance.sequences
      USER_SEQUENCE_KEYS.each_with_object({}) do |key, snap|
        snap[key] = sequences.key?(key) ? sequences[key] : :__absent__
      end
    end

    def restore_user_sequences(snapshot)
      sequences = Fabrication::Sequencer.instance.sequences
      snapshot.each do |key, val|
        if val == :__absent__
          sequences.delete(key)
        else
          sequences[key] = val
        end
      end
    end

    def fast_create_user(sym, overrides:)
      return nil if dirty?(:user)
      return nil unless callbacks_unchanged?(*user_tracked_models)
      return nil unless events_unchanged?(:user_created)
      return nil if any_plugin_setting_enabled?(:user) || !guards_pass?(:user)
      return nil if overrides.any? { |key, _| !USER_SAFE_KEYS.include?(key.to_sym) }
      return nil if unsafe_site_setting_modified?(USER_UNSAFE_SETTINGS_RE)

      opts = overrides.transform_keys(&:to_sym)
      spec = USER_FABRICATORS[sym]
      validated = validate_user_options(spec, opts: opts)
      return nil unless validated

      if validated[:refresh_auto_groups]
        return nil if dirty?(:user_auto_groups)
        return nil unless callbacks_unchanged?(GroupUser)
        return nil unless events_unchanged?(:user_added_to_group)
      end

      seq_snapshot = snapshot_user_sequences
      attrs = build_user_attributes(spec, opts: opts, validated: validated)
      ensure_default_password!
      conn = ActiveRecord::Base.connection
      result = exec_fast_insert(conn, build_user_sql(conn: conn, attrs: attrs))

      if result.empty?
        restore_user_sequences(seq_snapshot)
        return nil
      end

      if attrs[:admin] && attrs[:active] && SiteSetting.has_login_hint
        SiteSetting.has_login_hint = false
        SiteSetting.global_notice = ""
      end

      instantiate_record(User, result.first)
    end

    def validate_user_options(spec, opts:)
      return nil unless valid_booleans?(opts, USER_BOOLEAN_KEYS)
      return nil if opts.key?(:composition_mode) && !opts[:composition_mode].is_a?(Integer)
      if opts[:seen_before] && (opts.key?(:last_seen_at) || opts.key?(:previous_visit_at))
        return nil
      end
      return nil if opts.key?(:trust_level) && opts[:trust_level].nil?
      if opts.key?(:timezone) && opts[:timezone].present? &&
           ActiveSupport::TimeZone[opts[:timezone].to_s].blank?
        return nil
      end

      trust_level =
        if opts.key?(:trust_level)
          return nil unless opts[:trust_level].is_a?(Integer)
          opts[:trust_level]
        else
          spec[:trust_level]
        end
      return nil unless trust_level.between?(0, 4)

      refresh_flag = opts.fetch(:refresh_auto_groups, spec[:refresh_auto_groups])
      trust_level_transient = opts.fetch(:trust_level, spec[:trust_level_transient])

      { trust_level: trust_level, refresh_auto_groups: !!(refresh_flag || trust_level_transient) }
    end

    def build_user_attributes(spec, opts:, validated:)
      username =
        Fabrication::Sequencer.sequence("user_username") { |i| "#{spec[:user_prefix]}#{i}" }
      email =
        Fabrication::Sequencer
          .sequence("user_email") { |i| "#{spec[:user_prefix]}#{i}@#{spec[:email_domain]}" }
          .downcase
      ip_address = Fabrication::Sequencer.sequence("user_ip_address") { |i| "99.232.23.#{i % 254}" }
      user_name =
        spec[:name] || Fabrication::Sequencer.sequence("user_name") { |i| "A#{i} Moderator" }

      now = Time.zone.now.utc
      seen_before = opts.fetch(:seen_before, false)
      default_seen_at = seen_before ? 2.days.ago : nil
      default_comp_mode = UserOption.composition_mode_types[:markdown]

      {
        username: username,
        username_lower: username.downcase,
        name: user_name,
        email: email,
        normalized_email: UserEmail.normalize(email),
        admin: opts.fetch(:admin, spec[:admin]),
        moderator: opts.fetch(:moderator, spec[:moderator]),
        trust_level: validated[:trust_level],
        active: opts.fetch(:active, spec[:active]),
        approved: opts.fetch(:approved, false),
        staged: opts.fetch(:staged, spec[:staged]),
        ip_address: ip_address,
        title: opts[:title],
        now: now,
        created_at: opts[:created_at] || now,
        updated_at: opts[:updated_at] || now,
        last_seen_at: opts.fetch(:last_seen_at, default_seen_at),
        previous_visit_at: opts.fetch(:previous_visit_at, default_seen_at),
        last_posted_at: opts[:last_posted_at],
        first_seen_at: opts[:first_seen_at],
        suspended_at: opts[:suspended_at],
        suspended_till: opts[:suspended_till],
        silenced_till: opts[:silenced_till],
        timezone: opts.fetch(:timezone, "Etc/UTC"),
        composition_mode: opts.fetch(:composition_mode, default_comp_mode),
        token_hash: Digest::SHA256.hexdigest(SecureRandom.hex(16)),
        refresh_auto_groups: validated[:refresh_auto_groups],
      }
    end

    def build_user_sql(conn:, attrs:)
      now_sql = conn.quote(attrs[:now])
      created_sql = conn.quote(attrs[:created_at])
      updated_sql = conn.quote(attrs[:updated_at])
      email_sql = conn.quote(attrs[:email])
      ip_sql = conn.quote(attrs[:ip_address])
      norm_email_sql = conn.quote(attrs[:normalized_email])
      username_lower_sql = conn.quote(attrs[:username_lower])
      groups_cte =
        attrs[:refresh_auto_groups] ? build_user_groups_cte(attrs: attrs, now_sql: now_sql) : ""
      ip_limit = SiteSetting.max_new_accounts_per_registration_ip
      ip_guard_sql =
        if attrs[:trust_level] == 0 && ip_limit > 0
          "AND (SELECT COUNT(*) FROM users " \
            "WHERE trust_level = 0 AND ip_address = #{ip_sql}) < #{ip_limit.to_i}"
        else
          ""
        end

      <<~SQL
        WITH new_user AS (
          INSERT INTO users (
            username, username_lower, name, active, admin, moderator, trust_level,
            approved, staged, ip_address, locale, title,
            last_seen_at, previous_visit_at, last_posted_at, first_seen_at,
            suspended_at, suspended_till, silenced_till,
            views, flag_level, seen_notification_id, interactive_bot, created_at, updated_at
          )
          SELECT
            #{conn.quote(attrs[:username])}, #{username_lower_sql},
            #{conn.quote(attrs[:name])}, #{conn.quote(attrs[:active])},
            #{conn.quote(attrs[:admin])}, #{conn.quote(attrs[:moderator])}, #{attrs[:trust_level]},
            #{conn.quote(attrs[:approved])}, #{conn.quote(attrs[:staged])},
            #{ip_sql}, NULL,
            #{conn.quote(attrs[:title])}, #{conn.quote(attrs[:last_seen_at])},
            #{conn.quote(attrs[:previous_visit_at])}, #{conn.quote(attrs[:last_posted_at])},
            #{conn.quote(attrs[:first_seen_at])}, #{conn.quote(attrs[:suspended_at])},
            #{conn.quote(attrs[:suspended_till])}, #{conn.quote(attrs[:silenced_till])},
            0, 0, 0, FALSE, #{created_sql}, #{updated_sql}
          WHERE NOT EXISTS (
            SELECT 1 FROM user_emails WHERE normalized_email = #{norm_email_sql}
          )
          AND NOT EXISTS (
            SELECT 1 FROM user_emails WHERE lower(email) = #{email_sql}
          )
          AND NOT EXISTS (
            SELECT 1 FROM users WHERE username_lower = #{username_lower_sql}
          )
          AND NOT EXISTS (
            SELECT 1 FROM groups WHERE lower(name) = #{username_lower_sql}
          )
          #{ip_guard_sql}
          RETURNING *
        ),
        ins_email AS (
          INSERT INTO user_emails (
            user_id, email, "primary", normalized_email, created_at, updated_at
          )
          SELECT id, #{email_sql}, TRUE, #{norm_email_sql},
            #{now_sql}, #{now_sql}
          FROM new_user
        ),
        ins_pwd AS (
          INSERT INTO user_passwords (
            user_id, password_hash, password_salt, password_algorithm, created_at, updated_at
          )
          SELECT id, #{conn.quote(@default_password_hash)}, #{conn.quote(@default_password_salt)},
            #{conn.quote(@default_password_algo)}, #{now_sql}, #{now_sql}
          FROM new_user
        ),
        ins_token AS (
          INSERT INTO email_tokens (
            user_id, email, confirmed, expired, token_hash, scope, created_at, updated_at
          )
          SELECT id, #{email_sql}, FALSE, FALSE, #{conn.quote(attrs[:token_hash])}, 1,
            #{now_sql}, #{now_sql}
          FROM new_user
        ),
        ins_stat AS (
          INSERT INTO user_stats (user_id, new_since)
          SELECT id, #{now_sql} FROM new_user
        ),
        ins_opt AS (
          INSERT INTO user_options (
            user_id, composition_mode, timezone,
            email_digests, digest_after_minutes, auto_track_topics_after_msecs,
            new_topic_duration_minutes, email_in_reply_to, notification_level_when_replying
          )
          SELECT id, #{attrs[:composition_mode]}, #{conn.quote(attrs[:timezone])},
            TRUE, 10080, 300000, 2880, FALSE, 2
          FROM new_user
        ),
        ins_prof AS (
          INSERT INTO user_profiles (user_id, views)
          SELECT id, 0 FROM new_user
        ),
        ins_avatar AS (
          INSERT INTO user_avatars (user_id, created_at, updated_at)
          SELECT id, #{now_sql}, #{now_sql} FROM new_user
        )#{groups_cte}
        SELECT * FROM new_user
      SQL
    end

    def build_user_groups_cte(attrs:, now_sql:)
      group_ids = (0..attrs[:trust_level]).map { |level| 10 + level }
      group_ids << 1 if attrs[:admin]
      group_ids << 2 if attrs[:moderator]
      group_ids << 3 if attrs[:admin] || attrs[:moderator]
      group_ids.uniq!

      <<~SQL
        , ins_groups AS (
          INSERT INTO group_users (
            group_id, user_id, notification_level, owner, created_at, updated_at
          )
          SELECT grp.id, nu.id, COALESCE(grp.default_notification_level, 3), FALSE,
            #{now_sql}, #{now_sql}
          FROM new_user nu
          INNER JOIN groups grp ON grp.id IN (#{group_ids.join(",")})
          RETURNING group_id
        ),
        upd_groups AS (
          UPDATE groups SET user_count = user_count + 1
          WHERE id IN (SELECT group_id FROM ins_groups)
        )
      SQL
    end

    def fast_create_topic(overrides)
      return nil if dirty?(:topic)
      return nil unless Topic.update_featured_topics == false
      return nil if Topic.slug_computed_callbacks.present?
      return nil unless callbacks_unchanged?(Topic)
      return nil if any_plugin_setting_enabled?(:topic) || !guards_pass?(:topic)
      return nil if overrides.any? { |key, _| !TOPIC_SAFE_KEYS.include?(key.to_sym) }
      return nil if unsafe_site_setting_modified?(TOPIC_UNSAFE_SETTINGS_RE)

      opts = overrides.transform_keys(&:to_sym)
      return nil unless valid_booleans?(opts, TOPIC_BOOLEAN_KEYS)
      return nil unless valid_integers?(opts, %i[views])
      return nil unless opts.fetch(:archetype, Archetype.default) == Archetype.default
      return nil if opts.key?(:user) && (!opts[:user].is_a?(User) || !opts[:user].persisted?)
      return nil if opts.key?(:category) && opts.key?(:category_id)

      category = opts[:category]
      if opts.key?(:category) && !category.nil?
        return nil unless category.is_a?(Category) && category.persisted?
        if category.auto_close_hours.present? || category.default_slow_mode_seconds.present?
          return nil
        end
      elsif opts[:category_id]
        return nil if dirty?(:topic_by_category_id)
        return nil unless opts[:category_id].is_a?(Integer)
      end

      user = opts[:user] || Fabricate(:user)
      return nil unless user&.id

      title = Fabrication::Sequencer.sequence("topic_title") { |i| "This is a test topic #{i}" }
      slug = title.downcase.tr(" ", "-")
      category_id = opts[:category_id] || category&.id || SiteSetting.uncategorized_category_id

      conn = ActiveRecord::Base.connection
      sql =
        build_topic_sql(
          conn: conn,
          opts: opts,
          title: title,
          slug: slug,
          user_id: user.id,
          category_id: category_id,
        )

      record = instantiate_record(Topic, exec_fast_insert(conn, sql).first)
      record.association(:user).target = user
      record.association(:category).target = category if category
      record
    end

    def build_topic_sql(conn:, opts:, title:, slug:, user_id:, category_id:)
      now = Time.zone.now.utc
      created_at = opts[:created_at] || now
      updated_at = opts[:updated_at] || now
      bumped_at = opts[:bumped_at] || now
      category_cte =
        if category_id
          <<~SQL
            , upd_cat AS (
              UPDATE categories SET topic_count = topic_count + 1 WHERE id = #{category_id.to_i}
            )
          SQL
        else
          ""
        end

      <<~SQL
        WITH new_topic AS (
          INSERT INTO topics (
            title, fancy_title, slug, user_id, last_post_user_id, category_id,
            views, posts_count, reply_count, highest_post_number, highest_staff_post_number,
            like_count, incoming_link_count, moderator_posts_count,
            closed, archived, visible, has_summary, archetype, subtype,
            notify_moderators_count, spam_count, percent_rank, participant_count,
            pinned_globally, pinned_at, pinned_until, deleted_at, last_posted_at,
            featured_link, locale, external_id, reviewable_score, slow_mode_seconds,
            bumped_at, created_at, updated_at
          ) VALUES (
            #{conn.quote(title)}, #{conn.quote(title)}, #{conn.quote(slug)},
            #{user_id.to_i}, #{user_id.to_i}, #{conn.quote(category_id)},
            #{opts.fetch(:views, 0)}, 0, 0, 0, 0,
            0, 0, 0,
            #{conn.quote(opts.fetch(:closed, false))},
            #{conn.quote(opts.fetch(:archived, false))},
            #{conn.quote(opts.fetch(:visible, true))}, FALSE,
            'regular', #{conn.quote(opts[:subtype])},
            0, 0, 1.0, 1,
            #{conn.quote(opts.fetch(:pinned_globally, false))},
            #{conn.quote(opts[:pinned_at])}, #{conn.quote(opts[:pinned_until])},
            #{conn.quote(opts[:deleted_at])}, #{conn.quote(opts[:last_posted_at])},
            NULL, NULL, NULL, 0.0, 0,
            #{conn.quote(bumped_at)}, #{conn.quote(created_at)}, #{conn.quote(updated_at)}
          ) RETURNING *
        )#{category_cte}
        SELECT * FROM new_topic
      SQL
    end

    def fast_create_post(overrides)
      return nil if dirty?(:post)
      return nil unless callbacks_unchanged?(Post)
      return nil if any_plugin_setting_enabled?(:post) || !guards_pass?(:post)
      return nil if overrides.any? { |key, _| !POST_SAFE_KEYS.include?(key.to_sym) }
      unless PostActionNotifier.instance_variable_get(:@disabled) &&
               UserActionManager.instance_variable_get(:@disabled)
        return nil
      end

      opts = overrides.transform_keys(&:to_sym)
      return nil unless valid_booleans?(opts, POST_BOOLEAN_KEYS)
      return nil unless valid_integers?(opts, %i[like_count reads post_type])
      return nil if opts[:cook_content]

      post_type = opts.fetch(:post_type, Post.types[:regular])
      return nil if post_type != Post.types[:regular]
      return nil if opts.key?(:percent_rank) && !opts[:percent_rank].is_a?(Numeric)

      percent_rank = (opts[:percent_rank] || 1.0).to_f
      return nil unless percent_rank.finite?

      cooked =
        if opts.key?(:cooked)
          return nil unless opts[:cooked].is_a?(String) && !opts[:cooked].empty?
          opts[:cooked]
        else
          "<p>Hello world</p>"
        end

      if opts.key?(:user)
        user_opt = opts[:user]
        return nil unless user_opt.is_a?(User) && user_opt.persisted?
        return nil if user_opt.association(:user_stat).loaded?
      end

      if opts.key?(:topic)
        topic_opt = opts[:topic]
        unless topic_opt.is_a?(Topic) && topic_opt.persisted? &&
                 topic_opt.archetype == Archetype.default && topic_opt.deleted_at.nil?
          return nil
        end
        return nil if topic_opt.og_image_upload_id.present? && SiteSetting.generate_topic_og_image
      end

      user = opts[:user] || Fabricate(:user, refresh_auto_groups: true)
      return nil unless user&.id

      topic = opts[:topic] || Fabricate(:topic, user: user)
      return nil unless topic&.id

      conn = ActiveRecord::Base.connection
      sql =
        build_post_sql(
          conn: conn,
          opts: opts,
          user_id: user.id,
          topic_id: topic.id,
          cooked: cooked,
          post_type: post_type,
          percent_rank: percent_rank,
        )

      record = instantiate_record(Post, exec_fast_insert(conn, sql).first)
      record.association(:user).target = user
      record.association(:topic).target = topic
      record
    end

    def build_post_sql(conn:, opts:, user_id:, topic_id:, cooked:, post_type:, percent_rank:)
      now = Time.zone.now.utc
      now_sql = conn.quote(now)
      created_sql = conn.quote(opts[:created_at] || now)
      updated_sql = conn.quote(opts[:updated_at] || now)

      <<~SQL
        WITH next_pn AS (
          SELECT COALESCE(MAX(post_number), 0) + 1 AS pn
          FROM posts
          WHERE topic_id = #{topic_id.to_i}
        ),
        upd_topic AS (
          UPDATE topics
          SET highest_post_number = (SELECT pn FROM next_pn),
              highest_staff_post_number = (SELECT pn FROM next_pn),
              posts_count = posts_count + 1
          WHERE id = #{topic_id.to_i}
          RETURNING archetype
        ),
        new_post AS (
          INSERT INTO posts (
            user_id, topic_id, post_number, sort_order, raw, cooked, post_type,
            last_editor_id, version, public_version, cook_method, baked_version,
            baked_at, last_version_at, word_count,
            reply_count, quote_count, off_topic_count, like_count, incoming_link_count,
            bookmark_count, reads, hidden, notify_moderators_count, spam_count,
            illegal_count, inappropriate_count, user_deleted, percent_rank,
            notify_user_count, like_score, wiki, self_edits, reply_quoted, via_email,
            deleted_at, created_at, updated_at
          )
          SELECT
            #{user_id.to_i}, #{topic_id.to_i}, pn, pn,
            'Hello world', #{conn.quote(cooked)}, #{post_type},
            #{user_id.to_i}, 1, 1, 1, #{Post::BAKED_VERSION},
            #{now_sql}, #{now_sql}, 2,
            0, 0, 0, #{opts.fetch(:like_count, 0)}, 0,
            0, #{opts.fetch(:reads, 0)}, #{conn.quote(opts.fetch(:hidden, false))},
            0, 0, 0, 0, FALSE, #{percent_rank},
            0, 0, #{conn.quote(opts.fetch(:wiki, false))}, 0, FALSE,
            #{conn.quote(opts.fetch(:via_email, false))},
            NULL, #{created_sql}, #{updated_sql}
          FROM next_pn
          RETURNING *
        ),
        upd_stat AS (
          UPDATE user_stats
          SET topic_count = topic_count + CASE
                WHEN (SELECT pn FROM next_pn) = 1
                  AND (SELECT archetype FROM upd_topic) = 'regular'
                THEN 1 ELSE 0
              END,
              post_count = post_count + CASE
                WHEN (SELECT pn FROM next_pn) > 1
                  AND (SELECT archetype FROM upd_topic) = 'regular'
                THEN 1 ELSE 0
              END
          WHERE user_id = #{user_id.to_i}
        )
        SELECT * FROM new_post
      SQL
    end

    def fast_create_category(overrides)
      return nil if dirty?(:category)
      return nil if MessageBus.instance_variable_get(:@tracking)
      if defined?(MessageBusTestSync) && MessageBusTestSync.instance_variable_get(:@pending)
        return nil
      end
      return nil unless callbacks_unchanged?(*category_tracked_models)
      return nil unless events_unchanged?(:category_created)
      return nil if any_plugin_setting_enabled?(:category) || !guards_pass?(:category)
      return nil if overrides.any? { |key, _| !CATEGORY_SAFE_KEYS.include?(key.to_sym) }
      return nil if unsafe_site_setting_modified?(CATEGORY_UNSAFE_SETTINGS_RE)

      opts = overrides.transform_keys(&:to_sym)
      return nil unless valid_booleans?(opts, CATEGORY_BOOLEAN_KEYS)
      unless valid_integers?(opts, %i[position topic_count post_count minimum_required_tags])
        return nil
      end
      return nil if opts.key?(:skip_category_definition) && !opts[:skip_category_definition]
      return nil if opts[:parent_category_id] || opts[:parent_category]
      return nil if opts.key?(:user) && (!opts[:user].is_a?(User) || !opts[:user].persisted?)
      if opts.key?(:sort_ascending) && ![nil, true, false].include?(opts[:sort_ascending])
        return nil
      end

      color = opts.fetch(:color) { SecureRandom.hex(3) }
      text_color = opts.fetch(:text_color, "FFFFFF")
      return nil unless color.is_a?(String) && text_color.is_a?(String)
      return nil unless HEX_COLOR_RE.match?(color) && HEX_COLOR_RE.match?(text_color)

      user = opts[:user] || Fabricate(:user)
      return nil unless user&.id

      name = Fabrication::Sequencer.sequence("category_name") { |i| "Amazing Category #{i}" }
      name_lower = name.downcase
      slug = name_lower.tr(" ", "-")

      conn = ActiveRecord::Base.connection
      sql =
        build_category_sql(
          conn: conn,
          opts: opts,
          name: name,
          name_lower: name_lower,
          slug: slug,
          color: color,
          text_color: text_color,
          user_id: user.id,
        )

      result = exec_fast_insert(conn, sql)
      Site.clear_cache
      Site.clear_anon_cache!
      record = instantiate_record(Category, result.first)
      record.skip_category_definition = true
      record.association(:user).target = user
      Jobs.enqueue(:index_category_for_search, category_id: record.id, force: true)
      record
    end

    def build_category_sql(conn:, opts:, name:, name_lower:, slug:, color:, text_color:, user_id:)
      now = Time.zone.now.utc
      now_sql = conn.quote(now)
      created_sql = conn.quote(opts[:created_at] || now)
      updated_sql = conn.quote(opts[:updated_at] || now)
      position_sql =
        opts.key?(:position) ? opts[:position].to_i.to_s : "(SELECT COUNT(*) FROM categories)"

      <<~SQL
        WITH new_cat AS (
          INSERT INTO categories (
            name, name_lower, slug, color, text_color, user_id, position,
            read_restricted, description, topic_count, post_count, locale,
            allow_badges, all_topics_wiki, default_view, sort_order, sort_ascending,
            show_subcategory_list, minimum_required_tags,
            created_at, updated_at
          ) VALUES (
            #{conn.quote(name)}, #{conn.quote(name_lower)}, #{conn.quote(slug)},
            #{conn.quote(color)}, #{conn.quote(text_color)}, #{user_id.to_i}, #{position_sql},
            #{conn.quote(opts.fetch(:read_restricted, false))},
            NULL,
            #{opts.fetch(:topic_count, 0)}, #{opts.fetch(:post_count, 0)},
            NULL,
            #{conn.quote(opts.fetch(:allow_badges, true))},
            #{conn.quote(opts.fetch(:all_topics_wiki, false))},
            #{conn.quote(opts[:default_view])}, #{conn.quote(opts[:sort_order])},
            #{conn.quote(opts[:sort_ascending])},
            #{conn.quote(opts.fetch(:show_subcategory_list, false))},
            #{opts.fetch(:minimum_required_tags, 0)},
            #{created_sql}, #{updated_sql}
          ) RETURNING *
        ),
        ins_setting AS (
          INSERT INTO category_settings (category_id, created_at, updated_at)
          SELECT id, #{now_sql}, #{now_sql} FROM new_cat
        )
        SELECT * FROM new_cat
      SQL
    end

    def register_core_dirty_models!
      register_dirty_model(WebHook, kinds: %i[all])
      register_dirty_model(WatchedWord, kinds: %i[user topic])
      register_dirty_model(ScreenedEmail, kinds: %i[user])
      register_dirty_model(ScreenedIpAddress, kinds: %i[user])
      register_dirty_model(Group, kinds: %i[user_auto_groups]) { |group| group.automatic? }
      register_dirty_model(GroupCategoryNotificationDefault, kinds: %i[user_auto_groups])
      register_dirty_model(GroupTagNotificationDefault, kinds: %i[user_auto_groups])
      register_dirty_model(CategoryCustomField, kinds: %i[category topic post user_auto_groups])
      register_dirty_model(TopicCustomField, kinds: %i[topic post])
      register_dirty_model(GroupCustomField, kinds: %i[user_auto_groups])
      register_dirty_model(UserCustomField, kinds: %i[user])
      register_dirty_model(PostCustomField, kinds: %i[post])
      register_dirty_model(Category, kinds: %i[topic_by_category_id]) do |category|
        has_topic_defaults =
          category.auto_close_hours.present? || category.default_slow_mode_seconds.present?
        if has_topic_defaults && category.id == SiteSetting.uncategorized_category_id
          FastFabricator.mark_dirty(:topic)
        end
        has_topic_defaults
      end
    end

    def install_method_hooks!
      Jobs.singleton_class.prepend(JobsProbeInterceptor)
      MiniSqlMultisiteConnection.prepend(DbAfterCommitProbeInterceptor)
      GroupCategoryNotificationDefault.singleton_class.prepend(GroupBatchSetDirtyTracker)
      GroupTagNotificationDefault.singleton_class.prepend(GroupBatchSetDirtyTracker)
      [Category, Topic, Group, User, Post].each { |klass| klass.prepend(CustomFieldsDirtyTracker) }
    end

    def attach_dirty_hook(entry)
      kinds = entry[:kinds]
      condition = entry[:condition]
      entry[:klass].after_save do
        if condition.nil? || condition.call(self)
          kinds.each { |kind| FastFabricator.mark_dirty(kind) }
        end
      end
    end

    def ensure_suite_ready!
      return if @suite_ready

      @suite_ready = true
      (user_tracked_models + category_tracked_models + [Topic, Post, GroupUser]).each do |klass|
        @baseline_callbacks[klass] = callback_snapshot(klass)
      end

      probe_boot_enabled_plugins!
    end

    def probe_boot_enabled_plugins!
      return if @boot_enabled_plugin_dirs.values.all?(&:empty?)

      TestSetup.test_setup
      @boot_enabled_plugin_dirs.each do |kind, dirs|
        next if dirs.empty? || @blocked_kinds.include?(kind)

        passed =
          begin
            probe_kind_parity!(kind)
          rescue StandardError
            false
          end

        if passed
          dirs.each { |dir| @probed_plugin_dirs[kind] << dir }
        else
          @blocked_kinds << kind
        end
      end
    end

    def probe_variant_parity!(kind, variant:)
      parity_ok = false
      previous_probing = @probing
      previous_bypass = @bypass_fast
      previous_jobs = @probe_enqueued_jobs
      previous_after_commit = @probe_after_commit_blocks

      ActiveRecord::Base.transaction(requires_new: true) do
        @bypass_fast = true
        parents = prepare_probe_parents(kind)

        written_tables = Set.new
        stock_jobs = []
        @probe_enqueued_jobs = stock_jobs
        @probe_after_commit_blocks = []
        tx = ActiveRecord::Base.connection.current_transaction
        tx_records_before = Array(tx.records).size

        stock_record =
          track_written_tables(written_tables) do
            record = create_probe_record(variant, parents: parents[:stock])
            tx_records = Array(tx.records)[tx_records_before..] || []
            run_probe_commit_hooks(kind, record, tx_records: tx_records)
            drain_probe_after_commit_blocks!
            record
          end
        @probe_after_commit_blocks = nil

        fast_jobs = []
        @probe_enqueued_jobs = fast_jobs
        @bypass_fast = false
        @probing = true
        @probe_fast_inserts = 0
        fast_record = create_probe_record(variant, parents: parents[:fast])
        @probe_enqueued_jobs = nil
        used_fast_path = @probe_fast_inserts > 0

        expected_tables = EXPECTED_WRITE_TABLES[kind] | @allowed_plugin_tables[kind]
        stock_snapshot = probe_record_snapshot(kind, stock_record)
        fast_snapshot = probe_record_snapshot(kind, fast_record)

        parity_ok =
          used_fast_path && (written_tables - expected_tables).empty? &&
            stock_jobs.tally == fast_jobs.tally && stock_snapshot == fast_snapshot

        raise ActiveRecord::Rollback
      end

      parity_ok
    ensure
      @probing = previous_probing
      @bypass_fast = previous_bypass
      @probe_enqueued_jobs = previous_jobs
      @probe_after_commit_blocks = previous_after_commit
      Sidekiq::Worker.clear_all
      if kind == :category
        Site.clear_cache
        Site.clear_anon_cache!
      end
    end

    def prepare_probe_parents(kind)
      case kind
      when :user
        { stock: {}, fast: {} }
      when :topic, :category
        user = Fabricate(:user)
        { stock: { user: user }, fast: { user: user } }
      when :post
        stock_user = Fabricate(:user)
        fast_user = Fabricate(:user)
        stock_topic = Fabricate(:topic, user: stock_user)
        fast_topic = Fabricate(:topic, user: fast_user)
        stock = { user: stock_user, topic: stock_topic }
        fast = { user: fast_user, topic: fast_topic }
        { stock: stock, fast: fast }
      end
    end

    def create_probe_record(variant, parents:)
      case variant
      when :user
        Fabricate(:user, refresh_auto_groups: true)
      when :user_seen_before
        Fabricate(:user, seen_before: true)
      when :admin
        Fabricate(:admin)
      when :topic
        Fabricate(:topic, user: parents[:user])
      when :post
        Fabricate(:post, user: parents[:user], topic: parents[:topic])
      when :category
        Fabricate(:category, user: parents[:user])
      end
    end

    def probe_record_snapshot(kind, record)
      record.reload
      ignored = PROBE_IGNORED_ATTRS[kind]
      snapshot = { record: record.attributes.except(*ignored) }

      case kind
      when :user
        email_attrs = record.primary_email.reload.attributes
        password_attrs = record.user_password.reload.attributes
        token_attrs = record.email_tokens.first.attributes
        avatar_attrs = record.user_avatar.reload.attributes
        membership_ignored = %w[id user_id created_at updated_at first_unread_pm_at]
        snapshot[:last_seen_present] = !record.last_seen_at.nil?
        snapshot[:previous_visit_present] = !record.previous_visit_at.nil?
        snapshot[:password_valid] = record.confirm_password?("myawesomepassword")
        snapshot[:user_password] = password_attrs.except(
          *%w[id user_id password_hash password_salt created_at updated_at],
        )
        snapshot[:user_email] = email_attrs.except(
          *%w[id user_id email normalized_email created_at updated_at],
        )
        snapshot[:user_option] = record.user_option.reload.attributes.except("user_id")
        snapshot[:user_profile] = record.user_profile.reload.attributes.except("user_id")
        snapshot[:user_stat] = record.user_stat.reload.attributes.except("user_id", "new_since")
        snapshot[:user_avatar] = avatar_attrs.except(*%w[id user_id created_at updated_at])
        snapshot[:email_token] = token_attrs.except(
          *%w[id user_id email token_hash created_at updated_at],
        )
        snapshot[:group_users] = GroupUser
          .where(user_id: record.id)
          .order(:group_id)
          .map { |membership| membership.attributes.except(*membership_ignored) }
      when :category
        setting_attrs = record.category_setting.reload.attributes
        snapshot[:category_setting] = setting_attrs.except(
          *%w[id category_id created_at updated_at],
        )
      end

      snapshot
    end

    def run_probe_commit_hooks(kind, record, tx_records:)
      event_name =
        case kind
        when :user
          :user_created
        when :category
          :category_created
        end

      records_to_commit = tx_records.select { |rec| rec.is_a?(ActiveRecord::Base) }
      records_to_commit << record if records_to_commit.exclude?(record)

      if event_name
        fired = false
        watcher = ->(*_args) { fired = true }
        DiscourseEvent.on(event_name, &watcher)
        begin
          records_to_commit.each { |rec| rec.send(:_run_commit_callbacks) }
          DiscourseEvent.trigger(event_name, record) unless fired
        ensure
          DiscourseEvent.off(event_name, &watcher)
        end
      else
        records_to_commit.each { |rec| rec.send(:_run_commit_callbacks) }
      end
    end

    def drain_probe_after_commit_blocks!
      while (block = @probe_after_commit_blocks&.shift)
        block.call
      end
    end

    def track_written_tables(written_tables)
      callback = ->(*, payload) do
        next if %w[CACHE SCHEMA].include?(payload[:name])

        sql = payload[:sql].to_s
        sql.scan(WRITE_TABLE_RE) do |insert_or_delete_table, update_table|
          table = insert_or_delete_table || update_table
          written_tables << table.downcase if table
        end
      end

      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
        ActiveSupport::Notifications.subscribed(callback, "sql.mini_sql") { yield }
      end
    end

    def record_baselines!
      BASELINE_EVENTS.each do |event_name|
        @baseline_events[event_name] = DiscourseEvent.events[event_name]&.size || 0
      end
    end

    def discover_plugin_settings!
      plugins_by_dir =
        Discourse
          .plugins
          .each_with_object({}) do |plugin, map|
            next unless plugin.path

            dir_variants(File.dirname(plugin.path)).each { |dir| map[dir] = plugin }
          end

      @blocked_kinds.clear
      @boot_enabled_plugin_dirs.clear
      @plugin_settings = {
        user:
          collect_plugin_settings(
            kind: :user,
            models: user_tracked_models + [GroupUser],
            events: %i[user_created user_added_to_group],
            plugins_by_dir: plugins_by_dir,
          ),
        topic:
          collect_plugin_settings(
            kind: :topic,
            models: [Topic],
            events: [],
            plugins_by_dir: plugins_by_dir,
          ),
        post:
          collect_plugin_settings(
            kind: :post,
            models: [Post],
            events: [],
            plugins_by_dir: plugins_by_dir,
          ),
        category:
          collect_plugin_settings(
            kind: :category,
            models: category_tracked_models,
            events: %i[category_created],
            plugins_by_dir: plugins_by_dir,
          ),
      }
    end

    def collect_plugin_settings(kind:, models:, events:, plugins_by_dir:)
      settings = []
      allowed = @allowed_plugins[kind]

      events.each do |event_name|
        (DiscourseEvent.events[event_name] || []).each do |handler|
          plugin = plugin_for_proc(handler, plugins_by_dir: plugins_by_dir)
          record_discovered_plugin(kind:, plugin:, allowed:, settings:)
        end
      end

      models.each do |klass|
        include_updates = klass == User || klass == UserOption
        commit_events = include_updates ? %i[create update] : %i[create]
        commit_callbacks =
          klass._commit_callbacks.select do |callback|
            callback_fires_on_events?(callback, events: commit_events)
          end
        callbacks =
          klass._create_callbacks.to_a + klass._save_callbacks.to_a +
            klass._validate_callbacks.to_a + klass._validation_callbacks.to_a + commit_callbacks
        callbacks += klass._update_callbacks.to_a if include_updates

        callbacks.each do |callback|
          plugin =
            plugin_for_callback(klass: klass, callback: callback, plugins_by_dir: plugins_by_dir)
          record_discovered_plugin(kind:, plugin:, allowed:, settings:)
        end
      end

      settings.uniq
    end

    def record_discovered_plugin(kind:, plugin:, allowed:, settings:)
      return if plugin.nil?

      if plugin == :unknown_plugin
        @blocked_kinds << kind
      elsif allowed.include?(plugin.name.to_s)
        nil
      elsif plugin.enabled_site_setting && !plugin.enabled?
        settings << plugin.enabled_site_setting
      elsif plugin.path
        dir_variants(File.dirname(plugin.path)).each do |dir|
          @boot_enabled_plugin_dirs[kind] << dir
        end
      else
        @blocked_kinds << kind
      end
    end

    def callback_fires_on_events?(callback, events:)
      conditions = callback.instance_variable_get(:@if)
      return true if conditions.nil? || conditions.empty?

      conditions.each do |condition|
        next unless condition.is_a?(Proc)

        proc_binding = safe_proc_binding(condition)
        if proc_binding&.local_variable_defined?(:fire_on)
          fire_on = Array(proc_binding.local_variable_get(:fire_on))
          return (fire_on & events).any?
        end
      end

      true
    end

    def plugin_for_proc(proc_obj, plugins_by_dir:)
      location = proc_obj.source_location&.first
      if location&.include?("plugin/instance")
        recv = safe_proc_receiver(proc_obj)
        return recv if recv.is_a?(Plugin::Instance)
      end

      plugin_for_location(location, plugins_by_dir: plugins_by_dir)
    end

    def plugin_for_callback(klass:, callback:, plugins_by_dir:)
      filter = callback.filter
      if filter.is_a?(Proc)
        plugin_for_proc(filter, plugins_by_dir: plugins_by_dir)
      elsif filter.is_a?(Symbol)
        location = safe_method_location(klass, method_name: filter)
        plugin_for_location(location, plugins_by_dir: plugins_by_dir)
      else
        location = safe_object_filter_location(filter)
        plugin_for_location(location, plugins_by_dir: plugins_by_dir)
      end
    end

    def safe_object_filter_location(filter)
      if filter.class.name
        loc = Object.const_source_location(filter.class.name)&.first
        return loc if loc
      end

      filter.method(:validate).source_location&.first if filter.respond_to?(:validate)
    rescue NameError
      nil
    end

    def plugin_for_location(location, plugins_by_dir:)
      return nil unless location

      expanded = File.expand_path(location)
      real = canonical_path(location)
      matched =
        plugins_by_dir.find { |dir, _| expanded.start_with?(dir) || real.start_with?(dir) }&.last
      return matched if matched

      :unknown_plugin if location.include?("/plugins/") || expanded.include?("/plugins/")
    end

    def safe_proc_binding(proc_obj)
      proc_obj.binding
    rescue ArgumentError
      nil
    end

    def safe_proc_receiver(proc_obj)
      safe_proc_binding(proc_obj)&.receiver
    end

    def safe_method_location(klass, method_name:)
      klass.instance_method(method_name).source_location&.first
    rescue NameError
      nil
    end
  end
end

unless ENV["FAST_FABRICATOR"] == "0"
  RSpec.configure do |config|
    config.before(:suite) { FastFabricator.install! }
    config.around(:each) do |example|
      file_path = example.metadata[:absolute_file_path] || example.file_path
      FastFabricator.enter_example!(file_path: file_path)
      example.run
    ensure
      FastFabricator.leave_example!
    end
  end
end
