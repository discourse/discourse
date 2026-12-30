# frozen_string_literal: true

require "archetype"
require "digest/sha1"

class Post < ActiveRecord::Base
  include RateLimiter::OnCreateRecord
  include Trashable
  include Searchable
  include HasCustomFields
  include LimitedEdit
  include Localizable
  include HasPostUploadReferences
  include HasNestedReplyStats

  cattr_accessor :plugin_permitted_create_params, :plugin_permitted_update_params
  self.plugin_permitted_create_params = {}
  self.plugin_permitted_update_params = {}

  # increase this number to force a system wide post rebake
  # Recreate `index_for_rebake_old` when the number is increased
  # Version 1, was the initial version
  # Version 2 15-12-2017, introduces CommonMark and a huge number of onebox fixes
  BAKED_VERSION = 2

  # Time between the delete and permanent delete of a post
  PERMANENT_DELETE_TIMER = 5.minutes

  rate_limit
  rate_limit :limit_posts_per_day

  belongs_to :user
  belongs_to :topic

  belongs_to :reply_to_user, class_name: "User"

  has_many :post_replies
  has_many :replies, through: :post_replies
  has_many :post_actions, dependent: :destroy
  has_many :topic_links
  has_many :group_mentions, dependent: :destroy

  has_many :upload_references, as: :target, dependent: :destroy
  has_many :uploads, through: :upload_references

  has_one :post_stat

  has_many :bookmarks, as: :bookmarkable

  has_one :incoming_email

  has_many :post_details

  has_many :post_revisions
  has_many :revisions, -> { order(:number) }, foreign_key: :post_id, class_name: "PostRevision"

  has_many :moved_posts_as_old_post,
           class_name: "MovedPost",
           foreign_key: :old_post_id,
           dependent: :destroy
  has_many :moved_posts_as_new_post,
           class_name: "MovedPost",
           foreign_key: :new_post_id,
           dependent: :destroy

  has_many :user_actions, foreign_key: :target_post_id

  belongs_to :image_upload, class_name: "Upload"

  has_many :post_hotlinked_media, dependent: :destroy, class_name: "PostHotlinkedMedia"
  has_many :reviewables, as: :target, dependent: :destroy

  before_validation :reject_oversized_raw
  validates_with PostValidator, unless: :skip_validation
  MAX_EDIT_REASON_LENGTH = 1000
  validates :edit_reason, length: { maximum: MAX_EDIT_REASON_LENGTH }
  validate :run_cooked_post_validators, if: :raw_changed?

  before_save :ensure_edit_reason_length
  before_create :enforce_interactive_bot_post_limits
  before_update :ensure_first_post_is_not_whisper,
                if: -> do
                  will_save_change_to_post_type? || will_save_change_to_post_number? ||
                    will_save_change_to_topic_id?
                end
  after_commit :index_search

  # We can pass several creating options to a post via attributes
  attr_accessor :image_sizes,
                :quoted_post_numbers,
                :no_bump,
                :invalidate_oneboxes,
                :cooking_options,
                :system_generated_post_length_overhead,
                :system_generated_post_length_overhead_actor,
                :skip_unique_check,
                :skip_validation

  MISSING_UPLOADS = "missing uploads"
  MISSING_UPLOADS_IGNORED = "missing uploads ignored"
  NOTICE = "notice"
  RENDERING_USER_ID_CUSTOM_FIELD = "rendering_user_id"
  CATEGORY_DESCRIPTION_PROMPT_PREFIX = "category_description_prompt_prefix"

  SHORT_POST_CHARS = 1200
  WORD_PATTERN = /[[:word:]]+/

  register_custom_field_type(MISSING_UPLOADS, :json)
  register_custom_field_type(MISSING_UPLOADS_IGNORED, :boolean)

  register_custom_field_type(NOTICE, :json)
  register_custom_field_type(RENDERING_USER_ID_CUSTOM_FIELD, :integer)

  scope :private_posts_for_user,
        ->(user) do
          where(
            "topics.id IN (#{Topic::PRIVATE_MESSAGES_SQL_USER})
      OR topics.id IN (#{Topic::PRIVATE_MESSAGES_SQL_GROUP})",
            user_id: user.id,
          )
        end

  scope :by_newest, -> { order("created_at DESC, id DESC") }
  scope :by_post_number, -> { order("post_number ASC") }
  scope :with_user, -> { includes(:user) }
  scope :created_since, ->(time_ago) { where("posts.created_at > ?", time_ago) }
  scope :public_posts,
        -> { joins(:topic).where.not(topics: { archetype: Archetype.private_message }) }
  scope :private_posts,
        -> { joins(:topic).where("topics.archetype = ?", Archetype.private_message) }
  scope :with_topic_subtype, ->(subtype) { joins(:topic).where("topics.subtype = ?", subtype) }
  scope :visible, -> { joins(:topic).where("topics.visible = true").where(hidden: false) }
  # Adds the rules of Guardian#can_see_post? without removing existing conditions.
  # Admins are unchanged, including whispers. Nil means anonymous.
  # Use with_deleted to include permitted deleted posts.
  # Assumes an unaliased posts table; predicate overrides in plugins are not reflected.
  scope :secured, ->(guardian = nil) { (guardian || Guardian.new).filter_visible_posts(all) }

  # Post types only: does not authorize topic access or hidden/deleted state.
  scope :with_visible_post_types,
        ->(guardian = nil) do
          where("posts.post_type IN (?)", Topic.visible_post_types(guardian&.user))
        end

  scope :for_mailing_list,
        ->(user, since) do
          q =
            created_since(since).joins(
              "INNER JOIN (#{Topic.for_digest(user, Time.at(0)).select(:id).to_sql}) AS digest_topics ON digest_topics.id = posts.topic_id",
            ) # we want all topics with new content, regardless when they were created
              .order("posts.created_at ASC")

          q = q.where.not(post_type: Post.types[:whisper]) unless user.staff?
          q
        end

  scope :raw_match,
        ->(pattern, type = "string") do
          type = type&.downcase

          case type
          when "string"
            where("raw ILIKE ?", "%#{pattern}%")
          when "regex"
            where("raw ~* ?", "(?n)#{pattern}")
          end
        end

  scope :have_uploads,
        -> do
          where(
            "
          (
            posts.cooked LIKE '%<a %' OR
            posts.cooked LIKE '%<img %' OR
            posts.cooked LIKE '%<video %'
          ) AND (
            posts.cooked LIKE ? OR
            posts.cooked LIKE '%/original/%' OR
            posts.cooked LIKE '%/optimized/%' OR
            posts.cooked LIKE '%data-orig-src=%' OR
            posts.cooked LIKE '%/uploads/short-url/%'
          )",
            "%/uploads/#{RailsMultisite::ConnectionManagement.current_db}/%",
          )
        end

  delegate :username, to: :user

  def self.hidden_reasons
    @hidden_reasons ||=
      Enum.new(
        flag_threshold_reached: 1,
        flag_threshold_reached_again: 2,
        new_user_spam_threshold_reached: 3,
        flagged_by_tl3_user: 4,
        email_spam_header_found: 5,
        flagged_by_tl4_user: 6,
        email_authentication_result_header: 7,
        imported_as_unlisted: 8,
      )
  end

  def self.types
    @types ||= Enum.new(regular: 1, moderator_action: 2, small_action: 3, whisper: 4)
  end

  def self.cook_methods
    @cook_methods ||= Enum.new(regular: 1, raw_html: 2, email: 3)
  end

  def self.notices
    @notices ||= Enum.new(custom: "custom", new_user: "new_user", returning_user: "returning_user")
  end

  def self.recalculate_like_counts!(post_ids)
    DB.exec(
      <<~SQL,
        UPDATE posts
        SET like_count = (
          SELECT COUNT(*)
          FROM post_actions
          WHERE post_actions.post_id = posts.id
            AND post_actions.post_action_type_id = :like
            AND post_actions.deleted_at IS NULL
        ),
        like_score = (
          SELECT COALESCE(SUM(CASE WHEN users.moderator OR users.admin THEN :staff_like_weight ELSE 1 END), 0)
          FROM post_actions
          INNER JOIN users ON users.id = post_actions.user_id
          WHERE post_actions.post_id = posts.id
            AND post_actions.post_action_type_id = :like
            AND post_actions.deleted_at IS NULL
        )
        WHERE posts.id IN (:post_ids)
      SQL
      post_ids:,
      like: PostActionType::LIKE_POST_ACTION_ID,
      staff_like_weight: SiteSetting.staff_like_weight,
    )
  end

  def self.count_words(raw)
    raw.scan(WORD_PATTERN).size
  end

  def self.find_by_detail(key, value)
    includes(:post_details).find_by(post_details: { key: key, value: value })
  end

  def self.find_by_number(topic_id, post_number)
    find_by(topic_id: topic_id, post_number: post_number)
  end

  def whisper?
    post_type == Post.types[:whisper]
  end

  def small_action?
    post_type == Post.types[:small_action]
  end

  def add_detail(key, value, extra = nil)
    post_details.build(key: key, value: value, extra: extra)
  end

  def default_rate_limiter
    super unless user&.interactive_bot?
  end

  def limit_posts_per_day
    if user && user.new_user_posting_on_first_day? && post_number && post_number > 1
      RateLimiter.new(user, "first-day-replies-per-day", user.first_day_replies_limit, 1.day.to_i)
    end
  end

  def readers_count
    read_count = reads - 1 # Excludes poster
    read_count < 0 ? 0 : read_count
  end

  def publish_change_to_clients!(type, opts = {})
    if %i[created revised].include?(type) && DB.transaction_open?
      publish_change_after_commit(id, type, opts.dup)
      return
    end

    publish_change_now!(type, **opts)
  end

  def publish_message!(channel, message, opts = {})
    return unless topic

    if Topic.visible_post_types.include?(post_type)
      opts.merge!(topic.secure_audience_publish_messages)
    else
      user_ids = User.human_users.where("admin OR moderator OR id = ?", user_id).pluck(:id)

      # Hidden post types are staff-only, but a private message's audience still
      # bounds who may learn the topic exists.
      user_ids &= topic.secure_audience_publish_messages[:user_ids] if topic.private_message?

      opts[:user_ids] = user_ids
    end

    MessageBus.publish(channel, message, opts) if opts[:user_ids] != [] && opts[:group_ids] != []
  end

  def trash!(trashed_by = nil)
    topic_links.each(&:destroy)
    save_custom_fields if custom_fields.delete(Post::NOTICE)
    super(trashed_by)
  end

  def recover!
    super
    recover_public_post_actions
    TopicLink.extract_from(self)
    QuotedPost.extract_from(self)
    extract_quoted_post_numbers
    save_reply_relationships
    topic.category.update_latest if topic && topic.category_id && topic.category
  end

  # The key we use in redis to ensure unique posts
  def unique_post_key
    "unique#{topic&.private_message? ? "-pm" : ""}-post-#{user_id}:#{raw_hash}"
  end

  def store_unique_post_key
    if SiteSetting.unique_posts_mins > 0
      Discourse.redis.setex(unique_post_key, SiteSetting.unique_posts_mins.minutes.to_i, id)
    end
  end

  def matches_recent_post?
    post_id = Discourse.redis.get(unique_post_key)
    post_id != nil && post_id.to_i != id
  end

  def raw_hash
    return if raw.blank?
    Digest::SHA1.hexdigest(raw)
  end

  def self.allowed_image_classes
    @allowed_image_classes ||= %w[avatar favicon thumbnail emoji ytp-thumbnail-image]
  end

  # For plugins that store content from inside `selector`. Read-only, from before the onebox step.
  # Hashtags, group mentions and quotes there follow the topic and the author.
  def doc_for_plugins(selector)
    doc = post_analyzer.doc_without_oneboxes
    return doc if post_analyzer.cooks_for?(topic_id:, user_id:)

    varying = ".hashtag-raw, .hashtag-cooked, .mention-group, aside.quote"
    return doc if doc.css(selector).none? { |element| element.at_css(varying) }

    post_analyzer.doc_without_oneboxes({ topic_id:, user_id: })
  end

  def post_analyzer
    @post_analyzers ||= {}
    @post_analyzers[raw_hash] ||= PostAnalyzer.new(raw, topic_id, analyzer_cook_options)
  end

  %w[
    raw_mentions
    linked_hosts
    embedded_media_count
    attachment_count
    link_count
    raw_links
    has_oneboxes?
  ].each { |attr| define_method(attr) { post_analyzer.public_send(attr) } }

  def add_nofollow?
    return false if user&.staff?
    user.blank? || SiteSetting.tl3_links_no_follow? || !user.has_trust_level?(TrustLevel[3])
  end

  def omit_nofollow?
    !add_nofollow?
  end

  def rendering_user_id
    custom_fields[RENDERING_USER_ID_CUSTOM_FIELD]
  end

  def rendering_user_id=(user_id)
    custom_fields[RENDERING_USER_ID_CUSTOM_FIELD] = user_id.nil? ? nil : user_id.to_i
  end

  def system_generated_post_length_overhead_for_validation
    return 0 unless system_generated_post_length_overhead_actor&.is_system_user?

    system_generated_post_length_overhead.to_i
  end

  def markdown_options(opts = {})
    options = opts.dup
    options[:cook_method] = cook_method

    # A rule in our Markdown pipeline may have Guardian checks that require a
    # user to be present. By default, use the last editing user because they
    # are more generally up to date than the creating user. Automated copies
    # may provide a rendering user whose permissions bound the copied raw
    # without changing its displayed authorship or edit attribution.
    options[:user_id] = rendering_user_id || last_editor_id
    options[:hashtag_user_ids] = [
      user_id,
      last_editor_id,
      rendering_user_id,
      *post_revisions.pluck(:user_id),
      *system_message_recipient_ids,
    ].compact.uniq
    options[:omit_nofollow] = true if omit_nofollow?
    options[:topic_id] ||= topic_id if topic_id.present?
    options[:post_id] = id
    options
  end

  def cook(raw, opts = {})
    # For some posts, for example those imported via RSS, we support raw HTML. In that
    # case we can skip the rendering pipeline.
    return raw if cook_method == Post.cook_methods[:raw_html]

    options = markdown_options(opts)

    if should_secure_uploads?
      each_upload_url do |url|
        uri = URI.parse(url)
        if FileHelper.is_supported_media?(File.basename(uri.path))
          raw =
            raw.sub(url) do
              Rails.application.routes.url_for(
                controller: "uploads",
                action: "show_secure",
                path: uri.path[1..-1],
                host: Discourse.current_hostname,
              )
            end
        end
      end
    end

    cooked =
      post_analyzer.cook(raw, options) { |url, onebox, doc| onebox_allowed?(url, onebox, doc) }

    new_cooked = Plugin::Filter.apply(:after_post_cook, self, cooked)

    if post_type == Post.types[:regular]
      if new_cooked != cooked && new_cooked.blank?
        Rails.logger.debug("Plugin is blanking out post: #{self.url}\nraw: #{raw}")
      elsif new_cooked.blank?
        Rails.logger.debug("Blank post detected post: #{self.url}\nraw: #{raw}")
      end
    end

    new_cooked
  end

  def cook_localization(raw, localizer_id)
    post_analyzer.cook(raw, cooking_options || {}) do |url, onebox, doc|
      onebox_allowed?(url, onebox, doc, extra_writer_id: localizer_id)
    end
  end

  def onebox_allowed?(url, onebox, doc, extra_writer_id: nil)
    return true if !PostAnalyzer.unvalidated_media?(onebox, url)

    limit = unvalidated_media_limit(extra_writer_id)
    limit.nil? || PostAnalyzer.embedded_media_count(doc) < limit
  end

  # Sometimes the post is being edited by someone else, for example, a mod.
  # If that's the case, they should not be bound by the original poster's
  # restrictions, for example on not posting images.
  def acting_user
    @acting_user || user
  end

  def acting_user=(pu)
    @acting_user = pu
  end

  def last_editor
    last_editor_id ? (User.find_by_id(last_editor_id) || user) : user
  end

  def allowed_spam_hosts
    hosts =
      SiteSetting
        .allowed_spam_host_domains
        .split("|")
        .map { |h| h.strip }
        .reject { |h| !h.include?(".") }

    hosts << GlobalSetting.hostname
    hosts << RailsMultisite::ConnectionManagement.current_hostname
  end

  def total_hosts_usage
    hosts = linked_hosts.clone
    allowlisted = allowed_spam_hosts

    hosts.reject! { |h| allowlisted.any? { |w| h == w || h.end_with?(".#{w}") } }

    return hosts if hosts.length == 0

    TopicLink
      .where(domain: hosts.keys, user_id: acting_user.id)
      .group(:domain, :post_id)
      .count
      .each_key do |tuple|
        domain = tuple[0]
        hosts[domain] = (hosts[domain] || 0) + 1
      end

    hosts
  end

  # Prevent new users from posting the same hosts too many times.
  def has_host_spam?
    if acting_user.present? &&
         (
           acting_user.staged? || acting_user.mature_staged? ||
             acting_user.has_trust_level?(TrustLevel[1])
         )
      return false
    end
    return false if topic&.private_message?

    total_hosts_usage.values.any? { |count| count >= SiteSetting.newuser_spam_host_threshold }
  end

  def archetype
    topic&.archetype
  end

  def self.regular_order
    order(:sort_order, :post_number)
  end

  def self.reverse_order
    order("sort_order desc, post_number desc")
  end

  def self.summary(topic_id)
    topic_id = topic_id.to_i

    # percent rank has tons of ties
    where(topic_id: topic_id).where(
      [
        "posts.id = ANY(
          (
            SELECT posts.id
            FROM posts
            WHERE posts.topic_id = #{topic_id.to_i}
            AND posts.post_number = 1
          ) UNION
          (
            SELECT p1.id
            FROM posts p1
            WHERE p1.percent_rank <= ?
            AND p1.topic_id = #{topic_id.to_i}
            ORDER BY p1.percent_rank
            LIMIT ?
          )
        )",
        SiteSetting.summary_percent_filter.to_f / 100.0,
        SiteSetting.summary_max_results,
      ],
    )
  end

  def delete_post_notices
    custom_fields.delete(Post::NOTICE)
    save_custom_fields
  end

  def recover_public_post_actions
    PostAction
      .publics
      .with_deleted
      .where(post_id: id, id: custom_fields["deleted_public_actions"])
      .find_each do |post_action|
        post_action.recover!
        post_action.save!
      end

    custom_fields.delete("deleted_public_actions")
    save_custom_fields
  end

  def filter_quotes(parent_post = nil)
    return cooked if parent_post.blank?

    # We only filter quotes when there is exactly 1
    return cooked unless (quote_count == 1)

    parent_raw = parent_post.raw.sub(%r{\[quote.+/quote\]}m, "")

    if raw[parent_raw] || (parent_raw.size < SHORT_POST_CHARS)
      return cooked.sub(%r{\<aside.+\</aside\>}m, "")
    end

    cooked
  end

  def external_id
    "#{topic_id}/#{post_number}"
  end

  def reply_to_post
    return if reply_to_post_number.blank?
    @reply_to_post ||=
      Post.find_by(
        "topic_id = :topic_id AND post_number = :post_number",
        topic_id: topic_id,
        post_number: reply_to_post_number,
      )
  end

  # In a nested-view topic, a "root" reply (no reply_to_post_number) is
  # treated as targeting post 1, so the OP gets the :replied notification.
  # New callers that don't want this behavior should branch on the topic
  # type before calling.
  def reply_notification_target
    target_post_number = reply_to_post_number
    target_post_number = 1 if target_post_number.blank? && topic&.nested_view?
    return if target_post_number.blank?
    Post.find_by(
      "topic_id = :topic_id AND post_number = :post_number AND user_id <> :user_id",
      topic_id: topic_id,
      post_number: target_post_number,
      user_id: user_id,
    ).try(:user)
  end

  def self.excerpt(cooked, maxlength = nil, options = {})
    maxlength ||= SiteSetting.post_excerpt_maxlength
    PrettyText.excerpt(cooked, maxlength, options)
  end

  # Strip out most of the markup
  def excerpt(maxlength = nil, options = {})
    Post.excerpt(cooked, maxlength, options.merge(post: self))
  end

  def excerpt_for_topic
    Post.excerpt(
      cooked,
      SiteSetting.topic_excerpt_maxlength,
      strip_links: true,
      strip_images: true,
      post: self,
    )
  end

  def is_first_post?
    post_number.blank? ? topic.try(:highest_post_number) == 0 : post_number == 1
  end

  def system_message?
    is_first_post? && topic&.subtype == TopicSubtype.system_message
  end

  def is_last_reply?
    topic.try(:highest_post_number) == post_number && post_number != 1
  end

  def is_category_description?
    topic.present? && topic.is_category_topic? && is_first_post?
  end

  def sync_first_post_caches
    return if post_number > 1
    topic&.update_excerpt(excerpt_for_topic)
    sync_category_description
  end

  def sync_category_description(category = nil, notify_category_change: true)
    category ||= Category.find_by(topic_id:)
    return unless category
    return category if category.description_mode_simple?

    html = Category.first_paragraph_description(cooked)
    return unless html

    new_description = category_description_from_cooked(html)
    return category if category.description == new_description

    updated =
      Category.where(id: category.id, description_mode: :topic).update_all(
        description: new_description,
      )
    if updated > 0
      category.description = new_description
      category.publish_category
      if notify_category_change
        DB.after_commit do
          Site.clear_category_localization_cache
          DiscourseEvent.trigger(:category_description_changed, category)
        end
      end
    end
    category
  end

  def category_description_from_cooked(html = Category.first_paragraph_description(cooked))
    return unless html

    source = raw.lstrip
    prompt_prefix = custom_fields[CATEGORY_DESCRIPTION_PROMPT_PREFIX]
    return if prompt_prefix.present? && source.start_with?(prompt_prefix)
    return if source.start_with?("(Replace this first paragraph with a brief description")

    # Older bundled placeholders start with a parenthesis. Avoid loading every locale
    # on ordinary About edits, while still checking customized templates.
    other_locales =
      if source.start_with?("(", "（")
        I18n.available_locales
      else
        overrides =
          TranslationOverride
            .where(translation_key: %w[category.post_template category.replace_paragraph])
            .distinct
            .pluck(:locale)
        I18n.available_locales & overrides.map(&:to_sym)
      end
    locales = [I18n.locale, SiteSetting.default_locale.to_sym, :en] | other_locales
    html unless locales.any? { |locale| source.start_with?(Category.post_template(locale:)[..50]) }
  end

  def is_reply_by_email?
    via_email && post_number.present? && post_number > 1
  end

  def is_flagged?
    flags.count != 0
  end

  def post_action_type_view
    @post_action_type_view ||= PostActionTypeView.new
  end

  def flags
    post_actions.where(
      post_action_type_id: post_action_type_view.flag_types_without_additional_message.values,
      deleted_at: nil,
    )
  end

  def reviewable_flag
    ReviewableFlaggedPost.pending.find_by(target: self)
  end

  # NOTE (martin): This is turning into hack city; when changing this also
  # consider how it interacts with UploadSecurity and the uploads.rake tasks.
  def should_secure_uploads?
    return false if !SiteSetting.secure_uploads?
    topic_including_deleted = Topic.with_deleted.find_by(id: topic_id)
    return false if topic_including_deleted.blank?

    # NOTE: This is to be used for plugins where adding a new public upload
    # type that should not be secured via UploadSecurity.register_custom_public_type
    # is not an option. This also is not taken into account in the secure upload
    # rake tasks, and will more than likely change in future.
    modifier_result =
      DiscoursePluginRegistry.apply_modifier(
        :post_should_secure_uploads?,
        nil,
        self,
        topic_including_deleted,
      )
    return modifier_result if !modifier_result.nil?

    # NOTE: This is meant to be a stopgap solution to prevent secure uploads
    # in a single place (private messages) for sensitive admin data exports.
    # Ideally we would want a more comprehensive way of saying that certain
    # upload types get secured which is a hybrid/mixed mode secure uploads,
    # but for now this will do the trick.
    return topic_including_deleted.private_message? if SiteSetting.secure_uploads_pm_only?

    SiteSetting.login_required? || topic_including_deleted.private_message? ||
      topic_including_deleted.read_restricted_category?
  end

  def hide!(post_action_type_id, reason = nil, custom_message: nil, message_options: {})
    return if hidden?

    reason ||=
      (
        if hidden_at
          Post.hidden_reasons[:flag_threshold_reached_again]
        else
          Post.hidden_reasons[:flag_threshold_reached]
        end
      )

    hiding_again = hidden_at.present?
    should_reset_bumped_at = is_last_reply? && !whisper?

    Post.transaction do
      self.skip_validation = true
      should_update_user_stat = true

      update!(hidden: true, hidden_at: Time.zone.now, hidden_reason_id: reason)

      if is_first_post?
        topic.update_excerpt(nil)
        topic.localizations.update_all(excerpt: nil)
      end

      any_visible_posts_in_topic =
        Post.exists?(topic_id: topic_id, hidden: false, post_type: Post.types[:regular])

      if is_first_post? || !any_visible_posts_in_topic
        topic.update_status(
          "visible",
          false,
          Discourse.system_user,
          { visibility_reason_id: Topic.visibility_reasons[:op_flag_threshold_reached] },
        )
        should_update_user_stat = false
      end

      # We need to do this because TopicStatusUpdater also does the decrement
      # and we don't want to double count for the OP.
      UserStatCountUpdater.decrement!(self) if should_update_user_stat

      DiscourseEvent.trigger(:post_hidden, self)
    end

    # inform user
    if user.present?
      message_type = (custom_message || (hiding_again ? :post_hidden_again : :post_hidden)).to_s
      appeal_options =
        message_type == "queued_by_staff" ? {} : Dsa::AppealInstructions.message_options

      options = {
        **appeal_options,
        url: url,
        edit_delay: SiteSetting.cooldown_minutes_after_hiding_posts,
        **message_options,
      }

      ModerationNotice.enqueue(
        delay: 5.seconds,
        user: user,
        message_type: message_type,
        message_options: options,
        post_action_type_id:,
      )
    end

    topic.reset_bumped_at if should_reset_bumped_at
  end

  def unhide!
    Post.transaction do
      update!(hidden: false)
      restore_topic_excerpts if is_first_post?
      should_update_user_stat = true

      # NOTE: We have to consider `nil` a valid reason here because historically
      # topics didn't have a visibility_reason_id, if we didn't do this we would
      # break backwards compat since we cannot backfill data.
      hidden_because_of_op_flagging =
        topic.visibility_reason_id == Topic.visibility_reasons[:op_flag_threshold_reached] ||
          topic.visibility_reason_id.nil?

      if is_first_post? && hidden_because_of_op_flagging
        topic.update_status(
          "visible",
          true,
          Discourse.system_user,
          { visibility_reason_id: Topic.visibility_reasons[:op_unhidden] },
        )
        should_update_user_stat = false
      end

      topic.reset_bumped_at(self) if is_last_reply? && !whisper?

      # We need to do this because TopicStatusUpdater also does the increment
      # and we don't want to double count for the OP.
      UserStatCountUpdater.increment!(self) if should_update_user_stat

      save(validate: false)
    end

    publish_change_to_clients!(:acted)
  end

  def full_url(opts = {})
    "#{Discourse.base_url}#{url(opts)}"
  end

  def relative_url(opts = {})
    "#{Discourse.base_path}#{url(opts)}"
  end

  def url(opts = nil)
    opts ||= {}

    if topic
      Post.url(topic.slug, topic.id, post_number, opts)
    else
      "/404"
    end
  end

  def canonical_url
    topic_view = TopicView.new(topic, nil, post_number: post_number)

    page = ""

    page = "?page=#{topic_view.page}" if topic_view.page > 1

    "#{topic.url}#{page}#post_#{post_number}"
  end

  def unsubscribe_url(user)
    UnsubscribeKey.create_url_for(user, UnsubscribeKey::TOPIC_TYPE, post: self)
  end

  def self.url(slug, topic_id, post_number, opts = nil)
    opts ||= {}

    result = +"/t/"
    result << "#{slug}/" if !opts[:without_slug]

    if post_number == 1 && opts[:share_url]
      "#{result}#{topic_id}"
    else
      "#{result}#{topic_id}/#{post_number}"
    end
  end

  def self.urls(post_ids)
    ids = post_ids.map { |u| u }
    if ids.length > 0
      urls = {}
      Topic
        .joins(:posts)
        .where("posts.id" => ids)
        .select(["posts.id as post_id", "post_number", "topics.slug", "topics.title", "topics.id"])
        .each { |t| urls[t.post_id.to_i] = url(t.slug, t.id, t.post_number) }
      urls
    else
      {}
    end
  end

  def revise(updated_by, changes = {}, opts = {})
    PostRevisor.new(self).revise!(updated_by, changes, opts)
  end

  def self.rebake_old(limit, priority: :normal, rate_limiter: true)
    limiter =
      RateLimiter.new(
        nil,
        "global_periodical_rebake_limit",
        GlobalSetting.max_old_rebakes_per_15_minutes,
        900,
        global: true,
      )

    problems = []
    Post
      .where("baked_version IS NULL OR baked_version < ?", BAKED_VERSION)
      .order("id desc")
      .limit(limit)
      .pluck(:id)
      .each do |id|
        break if !limiter.can_perform?

        post = Post.find(id)
        post.rebake!(priority: priority)

        begin
          limiter.performed! if rate_limiter
        rescue RateLimiter::LimitExceeded
          break
        end
      rescue => e
        problems << { post: post, ex: e }

        attempts = post.custom_fields["rebake_attempts"].to_i

        if attempts > 3
          post.update_columns(baked_version: BAKED_VERSION)
          Discourse.warn_exception(
            e,
            message: "Can not rebake post# #{post.id} after 3 attempts, giving up",
          )
        else
          post.custom_fields["rebake_attempts"] = attempts + 1
          post.save_custom_fields
        end
      end
    problems
  end

  def rebake!(
    invalidate_broken_images: false,
    invalidate_oneboxes: false,
    priority: nil,
    skip_publish_rebaked_changes: false
  )
    new_cooked = cook(raw, topic_id:, invalidate_oneboxes:)
    old_cooked = cooked

    update_columns(cooked: new_cooked, baked_at: Time.zone.now, baked_version: BAKED_VERSION)

    sync_first_post_caches

    if invalidate_broken_images
      post_hotlinked_media.download_failed.destroy_all
      post_hotlinked_media.upload_create_failed.destroy_all
    end

    TopicLink.extract_from(self)
    QuotedPost.extract_from(self)

    rebake_localizations!

    trigger_post_process(bypass_bump: true, priority:)

    # Skip publishing if invalidating oneboxes - the ProcessPost job will
    # publish :revised after fetching fresh oneboxes, avoiding an intermediate
    # state where raw links are shown before oneboxes are loaded.
    should_publish = !skip_publish_rebaked_changes && !invalidate_oneboxes
    publish_change_to_clients!(:rebaked) if should_publish

    new_cooked != old_cooked
  end

  def rebake_localizations!
    return if !SiteSetting.content_localization_enabled

    localizations.find_each do |localization|
      Jobs.enqueue(:process_localized_cooked, post_localization_id: localization.id, recook: true)
    end
  end

  def set_owner(new_user, actor, skip_revision = false)
    return if user_id == new_user.id

    edit_reason = I18n.t("change_owner.post_revision_text", locale: SiteSetting.default_locale)

    old_user = user
    revise(
      actor,
      { raw: raw, user_id: new_user.id, edit_reason: edit_reason },
      bypass_bump: true,
      skip_revision: skip_revision,
      skip_validations: true,
    )

    result = topic.update_columns(last_post_user_id: new_user.id) if post_number ==
      topic.highest_post_number
    DiscourseEvent.trigger(:post_owner_changed, self, old_user, new_user)
    result
  end

  before_create do
    PostCreator.before_create_tasks(self)
    ensure_first_post_is_not_whisper
  end

  def self.estimate_posts_per_day
    val = Discourse.redis.get("estimated_posts_per_day")
    return val.to_i if val

    posts_per_day =
      Topic.listable_topics.secured.joins(:posts).merge(Post.created_since(30.days.ago)).count / 30
    Discourse.redis.setex("estimated_posts_per_day", 1.day.to_i, posts_per_day.to_s)
    posts_per_day
  end

  before_save do
    self.last_editor_id ||= user_id

    if will_save_change_to_raw?
      self.cooked = cook(raw, topic_id: topic_id, reuse: true) if !new_record?
      self.baked_at = Time.zone.now
      self.baked_version = BAKED_VERSION
    end

    self.locale = nil if locale.blank?
  end

  def advance_draft_sequence
    return if topic.blank? # could be deleted
    DraftSequence.next!(last_editor_id, topic.draft_key) if last_editor_id
  end

  # TODO: move to post-analyzer?
  # Determine what posts are quoted by this post
  def extract_quoted_post_numbers
    temp_collector = []

    # Create relationships for the quotes
    raw
      .scan(/\[quote=\"([^"]+)"\]/)
      .each do |quote|
        args = parse_quote_into_arguments(quote)
        # If the topic attribute is present, ensure it's the same topic
        if !(args[:topic].present? && topic_id != args[:topic]) && args[:post] != post_number
          temp_collector << args[:post]
        end
      end

    temp_collector.uniq!
    self.quoted_post_numbers = temp_collector
    self.quote_count = temp_collector.size
  end

  def save_reply_relationships
    add_to_quoted_post_numbers(reply_to_post_number)
    return if quoted_post_numbers.blank?

    # Create a reply relationship between quoted posts and this new post
    quoted_post_numbers.each do |p|
      post = Post.find_by(topic_id: topic_id, post_number: p)
      create_reply_relationship_with(post)
    end
  end

  # Enqueue post processing for this post
  def trigger_post_process(
    bypass_bump: false,
    priority: :normal,
    new_post: false,
    skip_pull_hotlinked_images: false
  )
    args = {
      bypass_bump: bypass_bump,
      cooking_options: cooking_options,
      rendering_user_id: rendering_user_id,
      new_post: new_post,
      post_id: id,
      skip_pull_hotlinked_images: skip_pull_hotlinked_images,
    }

    args[:image_sizes] = image_sizes if image_sizes.present?
    args[:invalidate_oneboxes] = true if invalidate_oneboxes.present?
    args[:queue] = priority.to_s if priority && priority != :normal

    Jobs.enqueue(:process_post, args)
    DiscourseEvent.trigger(:after_trigger_post_process, self)
  end

  def self.public_posts_count_per_day(
    start_date,
    end_date,
    category_id = nil,
    include_subcategories = false,
    group_ids = nil
  )
    result =
      public_posts.where(
        "posts.created_at >= ? AND posts.created_at <= ?",
        start_date,
        end_date,
      ).where(post_type: Post.types[:regular])

    if category_id
      if include_subcategories
        result = result.where("topics.category_id IN (?)", Category.subcategory_ids(category_id))
      else
        result = result.where("topics.category_id IN (?)", category_id)
      end
    end
    if group_ids
      result =
        result
          .joins("INNER JOIN users ON users.id = posts.user_id")
          .joins("INNER JOIN group_users ON group_users.user_id = users.id")
          .where("group_users.group_id IN (?)", group_ids)
    end

    result.group("date(posts.created_at)").order("date(posts.created_at)").count
  end

  def self.private_messages_count_per_day(start_date, end_date, topic_subtype)
    private_posts
      .with_topic_subtype(topic_subtype)
      .where("posts.created_at >= ? AND posts.created_at <= ?", start_date, end_date)
      .group("date(posts.created_at)")
      .order("date(posts.created_at)")
      .count
  end

  MAX_REPLY_LEVEL = 1000
  MAX_REPLY_IDS = 10_000
  MAX_REPLY_EDGES = 50_000

  def reply_ids(guardian = nil, only_replies_to_single_post: true)
    edges = Hash.new { |hash, key| hash[key] = [] }
    reply_counts = {}

    counts_branch =
      if only_replies_to_single_post
        <<~SQL
          UNION ALL
          (
            SELECT NULL::integer AS post_id, r.reply_post_id, COUNT(*) AS reply_count
            FROM bounded_reachable AS reached
              JOIN post_replies AS r ON r.reply_post_id = reached.id
            WHERE r.post_id <> r.reply_post_id
            GROUP BY r.reply_post_id
          )
        SQL
      else
        ""
      end

    DB
      .query(
        <<~SQL,
        WITH RECURSIVE reachable(id) AS (
          SELECT :post_id
          UNION
          SELECT r.reply_post_id
          FROM reachable AS reached
            JOIN post_replies AS r ON r.post_id = reached.id
            JOIN posts AS p ON p.id = r.reply_post_id
          WHERE r.post_id <> r.reply_post_id
            AND p.topic_id = :topic_id
        ), bounded_reachable(id) AS MATERIALIZED (
          SELECT id
          FROM reachable
          LIMIT :max_reachable
        )
        (
          SELECT r.post_id, r.reply_post_id, NULL::bigint AS reply_count
          FROM bounded_reachable AS parent
            JOIN post_replies AS r ON r.post_id = parent.id
            JOIN bounded_reachable AS child ON child.id = r.reply_post_id
          WHERE r.post_id <> r.reply_post_id
          LIMIT :max_edges
        )
        #{counts_branch}
      SQL
        post_id: id,
        topic_id: topic_id,
        max_reachable: MAX_REPLY_IDS + 1,
        max_edges: MAX_REPLY_EDGES,
      )
      .each do |row|
        if row.post_id
          edges[row.post_id] << row.reply_post_id
        else
          reply_counts[row.reply_post_id] = row.reply_count
        end
      end

    levels = {}
    frontier = [id]

    (1..MAX_REPLY_LEVEL).each do |level|
      discovered = []

      frontier.each do |parent|
        next unless edges.key?(parent)
        edges[parent].each do |reply_id|
          next if levels.key?(reply_id)
          levels[reply_id] = level
          discovered << reply_id
        end
      end

      break if discovered.empty?
      frontier = discovered
    end

    replies =
      levels
        .sort_by { |reply_id, _| reply_id }
        .filter_map do |reply_id, level|
          # ignore posts that aren't replies to exactly one post
          # for example it skips a post when it contains 2 quotes (which are replies) from different posts
          next if only_replies_to_single_post && reply_counts[reply_id] != 1
          { id: reply_id, level: level }
        end

    return [] if replies.empty?

    secured_ids = Post.secured(guardian).where(id: replies.map { |r| r[:id] }).pluck(:id).to_set

    replies.reject { |r| !secured_ids.include?(r[:id]) }
  end

  def revert_to(number)
    return if number >= version
    post_revision = PostRevision.find_by(post_id: id, number: (number + 1))
    post_revision.modifications.each do |attribute, change|
      attribute = "version" if attribute == "cached_version"
      self[attribute] = change[0]
    end
  end

  def self.rebake_all_quoted_posts(user_id)
    return if user_id.blank?

    DB.exec(<<~SQL, user_id)
      WITH user_quoted_posts AS (
        SELECT post_id
          FROM quoted_posts
         WHERE quoted_post_id IN (SELECT id FROM posts WHERE user_id = ?)
      )
      UPDATE posts
         SET baked_version = NULL
       WHERE baked_version IS NOT NULL
         AND id IN (SELECT post_id FROM user_quoted_posts)
    SQL
  end

  def seen?(user)
    PostTiming.where(topic_id: topic_id, post_number: post_number, user_id: user.id).exists?
  end

  def index_search
    Scheduler::Defer.later "Index post for search" do
      SearchIndexer.index(self)
    end
  end

  def locked?
    locked_by_id.present?
  end

  def update_uploads_secure_status(source:)
    if Discourse.store.external?
      uploads.each { |upload| upload.update_secure_status(source: source) }
    end
  end

  def self.find_missing_uploads(include_local_upload: true)
    missing_uploads = []
    missing_post_uploads = {}
    count = 0

    DistributedMutex.synchronize("find_missing_uploads", validity: 30.minutes) do
      PostCustomField.where(name: Post::MISSING_UPLOADS).delete_all

      query =
        Post
          .have_uploads
          .joins(:topic)
          .joins(
            "LEFT JOIN post_custom_fields ON posts.id = post_custom_fields.post_id AND post_custom_fields.name = '#{Post::MISSING_UPLOADS_IGNORED}'",
          )
          .where("post_custom_fields.id IS NULL")
          .select(:id, :cooked)

      query.find_in_batches do |posts|
        ids = posts.pluck(:id)
        sha1s =
          Upload
            .joins(:upload_references)
            .where(upload_references: { target_type: "Post" })
            .where("upload_references.target_id BETWEEN ? AND ?", ids.min, ids.max)
            .pluck(:sha1)

        posts.each do |post|
          post.each_upload_url do |src, path, sha1|
            next if sha1.present? && sha1s.include?(sha1)

            missing_post_uploads[post.id] ||= []

            if missing_uploads.include?(src)
              missing_post_uploads[post.id] << src
              next
            end

            upload_id = nil
            upload_id = Upload.where(sha1: sha1).pick(:id) if sha1.present?
            upload_id ||= yield(post, src, path, sha1)

            if upload_id.blank?
              missing_uploads << src
              missing_post_uploads[post.id] << src
            end
          end
        end
      end

      missing_post_uploads =
        missing_post_uploads.reject do |post_id, uploads|
          if uploads.present?
            PostCustomField.create!(
              post_id: post_id,
              name: Post::MISSING_UPLOADS,
              value: uploads.to_json,
            )
            count += uploads.count
          end

          uploads.empty?
        end
    end

    { uploads: missing_uploads, post_uploads: missing_post_uploads, count: count }
  end

  def owned_uploads_via_access_control
    Upload.where(access_control_post_id: id)
  end

  def image_url
    raw_url = image_upload&.url
    UrlHelper.cook_url(raw_url, secure: image_upload&.secure?, local: true) if raw_url
  end

  def cannot_permanently_delete_reason(user)
    if deleted_by_id == user&.id && deleted_at >= Post::PERMANENT_DELETE_TIMER.ago
      time_left =
        RateLimiter.time_left(
          Post::PERMANENT_DELETE_TIMER.to_i - Time.zone.now.to_i + deleted_at.to_i,
        )
      I18n.t("post.cannot_permanently_delete.wait_or_different_admin", time_left: time_left)
    end
  end

  def mentions
    PrettyText.extract_mentions(Nokogiri::HTML5.fragment(cooked))
  end

  # Leaves out quotes and oneboxes like `raw_mentions`, but reads the saved HTML.
  def cooked_mentions
    return raw_mentions if cooked.blank? || cook_method != Post.cook_methods[:regular]

    PrettyText.extract_mentions(PostStripper.strip(Nokogiri::HTML5.fragment(cooked)))
  end

  def embedded_media_limit(writer)
    return if writer.staff?
    return 0 if !writer.guardian.can_embed_media?
    return 0 if !writer.in_any_groups?(SiteSetting.skip_review_media_groups_map)

    SiteSetting.newuser_max_embedded_media if writer.trust_level == TrustLevel[0]
  end

  protected

  def publish_change_now!(type, skip_topic_stats: false, **opts)
    return unless topic

    message = {
      id: id,
      post_number: post_number,
      updated_at: Time.now.utc.as_json,
      user_id: user_id,
      last_editor_id: last_editor_id,
      type: type,
      version: version,
    }

    message[:username] = user&.username if type == :created
    message.merge!(opts)

    publish_message!("/topic/#{topic_id}", message)
    Topic.publish_stats_to_clients!(topic.id, type) unless skip_topic_stats
  end

  private

  def publish_change_after_commit(post_id, type, opts)
    DB.after_commit do
      posts = type == :revised ? Post.with_deleted : Post.all
      posts.find_by(id: post_id)&.publish_change_now!(type, **opts)
    rescue StandardError => error
      Discourse.warn_exception(error, message: "Failed to publish a committed post change")
    end
  end

  def ensure_first_post_is_not_whisper
    return if post_number != 1 || !whisper?

    errors.add(:base, I18n.t("move_posts.first_post_is_whisper"))
    throw :abort
  end

  def enforce_interactive_bot_post_limits
    return unless user&.interactive_bot? && !user.staff?

    # Keep the bot throttled even when validations are skipped or its posts are deleted.
    RateLimiter.new(user, "create_interactive_bot_post", 1, 1.second).performed!
    RateLimiter.new(
      user,
      "interactive_bot_posts_per_day",
      SiteSetting.max_interactive_bot_posts_per_day,
      1.day,
    ).performed!
  end

  def restore_topic_excerpts
    topic.update_excerpt(excerpt_for_topic)
    topic.localizations.each do |topic_localization|
      cooked = localizations.find_by(locale: topic_localization.locale)&.cooked
      topic_localization.update_excerpt(cooked:)
    end
  end

  def system_message_recipient_ids
    return [] if !system_message?

    topic.topic_allowed_users.pluck(:user_id)
  end

  def unvalidated_media_limit(extra_writer_id)
    writer_ids = [user_id, last_editor_id, *post_revisions.pluck(:user_id), extra_writer_id]

    User.where(id: writer_ids).filter_map { |writer| embedded_media_limit(writer) }.min
  end

  def run_cooked_post_validators
    DiscoursePluginRegistry.cooked_post_validators.each do |validator|
      validator.call(self, post_analyzer.doc_without_oneboxes)
    end
  end

  # Limits must count mentions and links that other cook methods and options leave out
  def analyzer_cook_options
    return if cook_method != Post.cook_methods[:regular] || cooking_options.present?

    markdown_options(topic_id:).tap { |options| options[:user_id] ||= user_id }
  end

  def ensure_edit_reason_length
    return if edit_reason.blank? || edit_reason.length <= MAX_EDIT_REASON_LENGTH

    errors.add(:edit_reason, :too_long, count: MAX_EDIT_REASON_LENGTH)
    throw :abort
  end

  def reject_oversized_raw
    return unless PostValidator.raw_exceeds_max_length?(self)

    PostValidator.new.validate(self)
    throw :abort
  end

  def access_control_post_id_for_upload
    id
  end

  def handle_video_thumbnail(thumbnail)
    if is_first_post? && !topic.image_upload_id
      topic.update_column(:image_upload_id, thumbnail.id)
      extra_sizes =
        ThemeModifierHelper.new(theme_ids: Theme.user_selectable.pluck(:id)).topic_thumbnail_sizes
      topic.generate_thumbnails!(extra_sizes: extra_sizes)
    end
  end

  def parse_quote_into_arguments(quote)
    return {} if quote.blank?
    args = ActiveSupport::HashWithIndifferentAccess.new
    quote.first.scan(/([a-z]+)\:(\d+)/).each { |arg| args[arg[0]] = arg[1].to_i }
    args
  end

  def add_to_quoted_post_numbers(num)
    return if num.blank?
    self.quoted_post_numbers ||= []
    quoted_post_numbers << num
  end

  def create_reply_relationship_with(post)
    return if post.nil? || deleted_at.present?
    post_reply = post.post_replies.new(reply_post_id: id)
    if post_reply.save
      if Topic.visible_post_types.include?(post_type)
        Post.where(id: post.id).update_all ["reply_count = reply_count + 1"]
      end
    end
  end
end

# == Schema Information
#
# Table name: posts
#
#  id                      :integer          not null, primary key
#  action_code             :string
#  baked_at                :datetime
#  baked_version           :integer
#  bookmark_count          :integer          default(0), not null
#  cook_method             :integer          default(1), not null
#  cooked                  :text             not null
#  deleted_at              :datetime
#  edit_reason             :string
#  hidden                  :boolean          default(FALSE), not null
#  hidden_at               :datetime
#  illegal_count           :integer          default(0), not null
#  inappropriate_count     :integer          default(0), not null
#  incoming_link_count     :integer          default(0), not null
#  last_version_at         :datetime         not null
#  like_count              :integer          default(0), not null
#  like_score              :integer          default(0), not null
#  locale                  :string(20)
#  notify_moderators_count :integer          default(0), not null
#  notify_user_count       :integer          default(0), not null
#  off_topic_count         :integer          default(0), not null
#  percent_rank            :float            default(1.0)
#  post_number             :integer          not null
#  post_type               :integer          default(1), not null
#  public_version          :integer          default(1), not null
#  qa_vote_count           :integer          default(0)
#  quote_count             :integer          default(0), not null
#  raw                     :text             not null
#  raw_email               :text
#  reads                   :integer          default(0), not null
#  reply_count             :integer          default(0), not null
#  reply_quoted            :boolean          default(FALSE), not null
#  reply_to_post_number    :integer
#  score                   :float
#  self_edits              :integer          default(0), not null
#  sort_order              :integer
#  spam_count              :integer          default(0), not null
#  user_deleted            :boolean          default(FALSE), not null
#  version                 :integer          default(1), not null
#  via_email               :boolean          default(FALSE), not null
#  wiki                    :boolean          default(FALSE), not null
#  word_count              :integer
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  deleted_by_id           :integer
#  hidden_reason_id        :integer
#  image_upload_id         :bigint
#  last_editor_id          :integer
#  locked_by_id            :integer
#  outbound_message_id     :string
#  reply_to_user_id        :integer
#  topic_id                :integer          not null
#  user_id                 :integer
#
# Indexes
#
#  idx_posts_created_at_topic_id                          (created_at,topic_id) WHERE (deleted_at IS NULL)
#  idx_posts_deleted_posts                                (topic_id,post_number) WHERE (deleted_at IS NOT NULL)
#  idx_posts_search_covering                              (id) WHERE ((deleted_at IS NULL) AND (NOT hidden))
#  idx_posts_user_id_deleted_at                           (user_id) WHERE (deleted_at IS NULL)
#  index_for_rebake_old                                   (id DESC) WHERE (((baked_version IS NULL) OR (baked_version < 2)) AND (deleted_at IS NULL))
#  index_posts_on_deleted_by_id                           (deleted_by_id) WHERE (deleted_by_id IS NOT NULL)
#  index_posts_on_id_and_baked_version                    (id DESC,baked_version) WHERE (deleted_at IS NULL)
#  index_posts_on_id_topic_id_where_not_deleted_or_empty  (id,topic_id) WHERE ((deleted_at IS NULL) AND (raw <> ''::text))
#  index_posts_on_image_upload_id                         (image_upload_id)
#  index_posts_on_last_editor_id                          (last_editor_id) WHERE (last_editor_id IS NOT NULL)
#  index_posts_on_locale                                  (locale)
#  index_posts_on_locked_by_id                            (locked_by_id) WHERE (locked_by_id IS NOT NULL)
#  index_posts_on_reply_to_user_id                        (reply_to_user_id) WHERE (reply_to_user_id IS NOT NULL)
#  index_posts_on_topic_id_and_created_at                 (topic_id,created_at)
#  index_posts_on_topic_id_and_percent_rank               (topic_id,percent_rank)
#  index_posts_on_topic_id_and_post_number                (topic_id,post_number) UNIQUE
#  index_posts_on_topic_id_and_reply_to_post_number       (topic_id,reply_to_post_number)
#  index_posts_on_topic_id_and_sort_order                 (topic_id,sort_order)
#  index_posts_on_updated_at_for_locale_detection         (updated_at DESC) WHERE ((deleted_at IS NULL) AND (user_id > 0) AND (locale IS NULL))
#  index_posts_on_updated_at_for_localization             (updated_at DESC) WHERE ((deleted_at IS NULL) AND (user_id > 0) AND (locale IS NOT NULL))
#  index_posts_on_user_id_and_created_at                  (user_id,created_at)
#  index_posts_user_and_likes                             (user_id,like_count DESC,created_at DESC) WHERE (post_number > 1)
#
