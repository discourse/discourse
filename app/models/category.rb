# frozen_string_literal: true

class Category < ActiveRecord::Base
  RESERVED_SLUGS = ["none"]

  self.ignored_columns = [:reviewable_by_group_id]

  include Searchable
  include Positionable
  include HasCustomFields
  include CategoryHashtag
  include AnonCacheInvalidator
  include HasDestroyedWebHook
  include Localizable
  include AclTarget

  # Ordered from least to most privileged; each permission also grants every
  # permission before it.
  ACL_PERMISSIONS = Acl::Permissions.new(:moderate, :manage_private_spaces)

  SLUG_REF_SEPARATOR = ":"
  DEFAULT_TEXT_COLORS = %w[FFFFFF 000000]

  # Set on a category that intentionally has no definition topic, so
  # `ensure_consistency!` does not backfill one for it.
  SKIP_DEFINITION_CUSTOM_FIELD = "skip_category_definition"

  register_custom_field_type(SKIP_DEFINITION_CUSTOM_FIELD, :boolean)

  belongs_to :topic
  belongs_to :topic_only_relative_url,
             -> { select "id, title, slug" },
             class_name: "Topic",
             foreign_key: "topic_id"

  belongs_to :user
  belongs_to :latest_post, class_name: "Post"
  belongs_to :uploaded_logo, class_name: "Upload"
  belongs_to :uploaded_logo_dark, class_name: "Upload"
  belongs_to :uploaded_background, class_name: "Upload"
  belongs_to :uploaded_background_dark, class_name: "Upload"

  has_many :topics
  has_many :category_users
  has_many :category_featured_topics
  has_many :featured_topics, through: :category_featured_topics, source: :topic
  has_many :category_localizations, dependent: :destroy

  has_many :category_groups, dependent: :destroy
  has_many :category_moderation_groups, dependent: :destroy
  has_many :category_posting_review_groups, dependent: :destroy
  has_many :topic_posting_review_records,
           -> { where(post_type: :topic) },
           class_name: "CategoryPostingReviewGroup"
  has_many :reply_posting_review_records,
           -> { where(post_type: :reply) },
           class_name: "CategoryPostingReviewGroup"
  has_many :groups, through: :category_groups
  has_many :moderating_groups, through: :category_moderation_groups, source: :group
  has_many :topic_posting_review_groups, through: :topic_posting_review_records, source: :group
  has_many :reply_posting_review_groups, through: :reply_posting_review_records, source: :group
  has_many :topic_timers, dependent: :destroy
  has_many :upload_references, as: :target, dependent: :destroy

  has_one :category_setting, dependent: :destroy

  delegate :auto_bump_cooldown_days,
           :num_auto_bump_daily,
           :num_auto_bump_daily=,
           :require_reply_approval,
           :require_reply_approval=,
           :require_reply_approval?,
           :require_topic_approval,
           :require_topic_approval=,
           :require_topic_approval?,
           :nested_replies_default,
           :nested_replies_default=,
           :topic_posting_review_mode,
           :topic_posting_review_mode=,
           :reply_posting_review_mode,
           :reply_posting_review_mode=,
           to: :category_setting,
           allow_nil: true

  has_and_belongs_to_many :web_hooks

  accepts_nested_attributes_for :category_setting, update_only: true
  accepts_nested_attributes_for :category_localizations, allow_destroy: true

  def nested_replies_conversion_completed?
    !!ActiveModel::Type::Boolean.new.cast(
      custom_fields[NestedReplies::CONVERSION_COMPLETED_CUSTOM_FIELD],
    )
  end

  def mark_nested_replies_conversion_completed!
    custom_fields[NestedReplies::CONVERSION_COMPLETED_CUSTOM_FIELD] = true
    save_custom_fields(true, run_validations: false)
  end

  def clear_nested_replies_conversion_completed!
    custom_fields.delete(NestedReplies::CONVERSION_COMPLETED_CUSTOM_FIELD)
    save_custom_fields(true, run_validations: false)
  end

  validates :user_id, presence: true

  validates :name,
            if:
              Proc.new { |c|
                c.new_record? || c.will_save_change_to_name? ||
                  c.will_save_change_to_parent_category_id?
              },
            presence: true,
            uniqueness: {
              scope: :parent_category_id,
              case_sensitive: false,
            },
            length: {
              in: 1..50,
            }

  validates :num_featured_topics, numericality: { only_integer: true, greater_than: 0 }
  validates :search_priority, inclusion: { in: Searchable::PRIORITIES.values }

  validate :emoji_exists
  validate :parent_category_validator
  validate :email_in_validator
  validate :ensure_slug
  validate :permissions_compatibility_validator
  validate :pseudogroup_permissions_validator
  validate :special_category_permissions_validator, on: :update
  validate :posting_review_groups_validator

  validates :default_slow_mode_seconds,
            numericality: {
              only_integer: true,
              greater_than: 0,
            },
            allow_nil: true
  validates :auto_close_hours,
            numericality: {
              greater_than: 0,
              less_than_or_equal_to: 87_600,
            },
            allow_nil: true
  validates :slug, exclusion: { in: RESERVED_SLUGS }
  validates :color, format: { with: /\A(\h{6}|\h{3})\z/ }
  validates :text_color, format: { with: /\A(\h{6}|\h{3})\z/ }
  validates :simple_description, length: { maximum: CategoryCreator::MAX_DESCRIPTION_LENGTH }

  before_validation :normalize_default_top_period
  before_validation :normalize_minimum_required_tags
  before_validation :normalize_simple_description, if: :description_mode_simple?

  before_save :apply_permissions
  before_save :downcase_email
  before_save :downcase_name
  before_save :ensure_category_setting
  before_save :clear_posting_review_groups_for_non_group_modes
  before_save :cook_simple_description, if: :description_mode_simple?
  after_create :create_category_definition
  after_create :delete_category_permalink
  after_update :rename_category_definition, if: :saved_change_to_name?
  after_update :create_category_permalink, if: :saved_change_to_slug?
  after_update :update_category_definition
  after_update :run_plugin_category_update_param_callbacks
  after_update :enqueue_category_hashtag_remap, if: :saved_change_to_hashtag_ref?
  after_update :clear_page_not_found_topics_cache, if: :saved_change_to_read_restricted?
  after_destroy :trash_category_definition
  after_destroy :clear_related_site_settings

  after_destroy :reset_topic_ids_cache
  after_destroy :clear_subcategory_ids
  after_destroy :publish_category_deletion
  after_destroy :remove_site_settings
  after_save :reset_topic_ids_cache
  after_save :clear_subcategory_ids
  after_save :clear_url_cache
  after_save :publish_discourse_stylesheet
  after_save :publish_category

  after_save do
    if saved_change_to_uploaded_logo_id? || saved_change_to_uploaded_logo_dark_id? ||
         saved_change_to_uploaded_background_id? || saved_change_to_uploaded_background_dark_id?
      upload_ids = [
        uploaded_logo_id,
        uploaded_logo_dark_id,
        uploaded_background_id,
        uploaded_background_dark_id,
      ]
      UploadReference.ensure_exist!(upload_ids: upload_ids, target: self)
    end
  end

  after_commit :enqueue_upload_security_updates, on: :update, if: :saved_change_to_read_restricted?
  after_commit :trigger_category_created_event, on: :create
  after_commit :trigger_category_updated_event, on: :update
  after_commit :trigger_category_destroyed_event, on: :destroy
  after_commit :clear_site_cache

  after_save_commit :index_search

  belongs_to :parent_category, class_name: "Category"
  has_many :subcategories, class_name: "Category", foreign_key: "parent_category_id"

  has_many :category_tags, dependent: :destroy
  has_many :tags, through: :category_tags
  has_many :base_tags, -> { where(target_tag_id: nil) }, through: :category_tags, source: :tag
  has_many :category_tag_groups, dependent: :destroy
  has_many :tag_groups, through: :category_tag_groups

  has_many :category_required_tag_groups, -> { order(order: :asc) }, dependent: :destroy
  has_many :sidebar_section_links, as: :linkable, dependent: :delete_all
  has_many :embeddable_hosts, dependent: :destroy

  has_many :category_form_templates, dependent: :destroy
  has_many :form_templates, through: :category_form_templates

  scope :latest, -> { order("topic_count DESC") }

  scope :secured,
        ->(guardian = nil) do
          ids = guardian.secure_category_ids if guardian

          if ids.present?
            where(
              "NOT categories.read_restricted OR categories.id IN (:cats)",
              cats: ids,
            ).references(:categories)
          else
            where("NOT categories.read_restricted").references(:categories)
          end
        end

  TOPIC_CREATION_PERMISSIONS = [:full]
  POST_CREATION_PERMISSIONS = %i[create_post full]

  scope :topic_create_allowed,
        ->(guardian, managers: true) do
          scoped = scoped_to_permissions(guardian, TOPIC_CREATION_PERMISSIONS, managers:)

          if !SiteSetting.allow_uncategorized_topics && !guardian.is_staff?
            scoped = scoped.where.not(id: SiteSetting.uncategorized_category_id)
          end

          scoped
        end

  scope :post_create_allowed,
        ->(guardian, managers: true) do
          scoped_to_permissions(guardian, POST_CREATION_PERMISSIONS, managers:)
        end

  scope :readable_by_groups,
        ->(group_ids) do
          all_group_ids =
            (
              Array(group_ids) +
                [Group::AUTO_GROUPS[:everyone], Group::AUTO_GROUPS[:logged_in_users]]
            ).uniq
          where(read_restricted: false).or(
            where(id: CategoryGroup.where(group_id: all_group_ids).select(:category_id)),
          )
        end

  scope :post_create_allowed_for_groups,
        ->(group_ids) do
          permissions = POST_CREATION_PERMISSIONS.map { |p| CategoryGroup.permission_types[p] }
          all_group_ids =
            (
              Array(group_ids) +
                [Group::AUTO_GROUPS[:everyone], Group::AUTO_GROUPS[:logged_in_users]]
            ).uniq
          where(
            "(NOT categories.read_restricted
              AND categories.id NOT IN (SELECT category_id FROM category_groups))
             OR categories.id IN (
               SELECT category_id
                 FROM category_groups
                WHERE permission_type IN (:permissions)
                  AND group_id IN (:group_ids)
             )",
            permissions:,
            group_ids: all_group_ids,
          )
        end

  scope :with_ancestors, ->(id) { where(<<~SQL, id) }
        id IN (
          WITH RECURSIVE ancestors(category_id) AS (
            SELECT ?::integer
            UNION
            SELECT parent_category_id
            FROM categories, ancestors
            WHERE id = ancestors.category_id
          )
          SELECT category_id FROM ancestors
        )
      SQL

  scope :with_parents, ->(ids) { where(<<~SQL, ids: ids) }
    id IN (:ids)
    OR
    id IN (SELECT DISTINCT parent_category_id FROM categories WHERE id IN (:ids))
  SQL

  scope :for_category_type,
        ->(type_id, type = nil) do
          if type_id == "all"
            all
          elsif type&.type_id == :discussion
            where.not(id: Categories::TypeRegistry.non_discussion_category_ids)
          else
            where(id: type.find_matches.select(:id))
          end
        end

  scope :matching_name_or_slug_ref,
        ->(filter) do
          filter = filter.to_s.strip.delete_prefix("#")
          next all if filter.blank?

          normalized_search =
            filter.tr("/", SLUG_REF_SEPARATOR).gsub(
              /#{Regexp.escape(SLUG_REF_SEPARATOR)}+/,
              SLUG_REF_SEPARATOR,
            )
          normalized_filter = "%#{ActiveRecord::Base.sanitize_sql_like(normalized_search)}%"

          where(
            "#{normalize_sql("categories.name")} ILIKE #{normalize_sql("?")} OR " \
              "#{normalize_sql("categories.slug")} ILIKE #{normalize_sql("?")} OR " \
              "EXISTS (
                SELECT 1
                FROM categories parent_categories
                WHERE parent_categories.id = categories.parent_category_id
                  AND #{normalize_sql("parent_categories.slug || '#{SLUG_REF_SEPARATOR}' || categories.slug")} ILIKE #{normalize_sql("?")}
              )",
            normalized_filter,
            normalized_filter,
            normalized_filter,
          )
        end

  delegate :post_template, to: "self.class"

  # permission is just used by serialization
  # we may consider wrapping this in another spot
  attr_accessor :displayable_topics,
                :permission,
                :subcategory_ids,
                :subcategory_list,
                :notification_level,
                :has_children,
                :subcategory_count

  attr_accessor :acting_user

  # Allows us to skip creating the category definition topic in tests.
  attr_accessor :skip_category_definition, :skip_publish

  enum :style_type, { square: 0, icon: 1, emoji: 2 }
  enum :description_mode, { topic: 0, simple: 1 }, prefix: true, validate: true

  def self.normalize_sql(expr)
    "lower(unaccent(#{expr}))"
  end

  def self.preload_user_fields!(guardian, categories)
    category_ids = categories.map(&:id)

    # Load notification levels
    notification_levels = CategoryUser.notification_levels_for(guardian.user)
    notification_levels.default = CategoryUser.default_notification_level

    # Load permissions
    allowed_topic_create_ids =
      if !guardian.is_admin? && !guardian.is_anonymous?
        Category.topic_create_allowed(guardian).where(id: category_ids).pluck(:id).to_set
      end

    # Load subcategory counts (used to fill has_children property)
    subcategory_count =
      Category.secured(guardian).where.not(parent_category_id: nil).group(:parent_category_id).count

    # Update category attributes
    categories.each do |category|
      category.notification_level = notification_levels[category[:id]]

      category.permission = CategoryGroup.permission_types[:full] if guardian.is_admin? ||
        allowed_topic_create_ids&.include?(category[:id])

      category.has_children = subcategory_count.key?(category[:id])

      category.subcategory_count = subcategory_count[category[:id]] if category.has_children
    end
  end

  def self.set_permission!(guardian, category)
    category.permission =
      if guardian.is_admin? || Category.topic_create_allowed(guardian).exists?(id: category.id)
        CategoryGroup.permission_types[:full]
      elsif guardian.can_post_in_category?(category)
        CategoryGroup.permission_types[:create_post]
      elsif guardian.can_see_category?(category)
        CategoryGroup.permission_types[:readonly]
      end

    category
  end

  def self.ancestors_of(category_ids)
    ancestor_ids = []

    SiteSetting.max_category_nesting.times do
      category_ids =
        where(id: category_ids)
          .where.not(parent_category_id: nil)
          .pluck("DISTINCT parent_category_id")

      ancestor_ids.concat(category_ids)

      break if category_ids.empty?
    end

    where(id: ancestor_ids)
  end

  def self.topic_id_cache
    @topic_id_cache ||= DistributedCache.new("category_topic_ids")
  end

  def self.topic_ids
    topic_id_cache.defer_get_set("ids") { Set.new(Category.pluck(:topic_id).compact) }
  end

  def self.reset_topic_ids_cache
    topic_id_cache.clear
  end

  def reset_topic_ids_cache
    Category.reset_topic_ids_cache
  end

  def category_types
    Categories::TypeRegistry
      .all
      .values
      .each_with_object({}) do |type_klass, result|
        result[type_klass.type_id] = type_klass.metadata if type_klass.category_matches?(self)
      end
  end

  def category_type_site_setting_names
    category_types
      .values
      .filter_map { |type_metadata| type_metadata.dig(:configuration_schema, :site_settings) }
      .flatten(1)
      .map { |setting| setting[:key].to_sym }
      .uniq
  end

  def emoji_exists
    errors.add(:emoji, :invalid) if emoji.present? && !Emoji.exists?(emoji)
  end

  # Accepts an array of slugs with each item in the array
  # Returns the category ids of the last slug in the array. The slugs array has to follow the proper category
  # nesting hierarchy. If any of the slug in the array is invalid or if the slugs array does not follow the proper
  # category nesting hierarchy, nil is returned.
  #
  # When only a single slug is provided, the category id of all the categories with that slug is returned.
  def self.ids_from_slugs(slugs)
    return [] if slugs.blank?

    params = {}
    params_index = 0
    slug_method = SiteSetting.slug_generation_method == "none" ? :encoded : nil

    sqls =
      slugs.map do |slug|
        category_slugs =
          slug
            .split(":")
            .first(SiteSetting.max_category_nesting)
            .map { |part| Slug.for(part, "", method: slug_method) }

        sql = ""

        if category_slugs.length == 1
          params[:"slug_#{params_index}"] = category_slugs.first
          sql = "SELECT id FROM categories WHERE slug = :slug_#{params_index}"
          params_index += 1
        else
          category_slugs.each_with_index do |category_slug, index|
            params[:"slug_#{params_index}"] = category_slug

            sql =
              if index == 0
                "SELECT id FROM categories WHERE slug = :slug_#{params_index} AND parent_category_id IS NULL"
              else
                "SELECT id FROM categories WHERE parent_category_id = (#{sql}) AND slug = :slug_#{params_index}"
              end

            params_index += 1
          end
        end

        sql
      end

    DB.query_single(sqls.join("\nUNION ALL\n"), params)
  end

  @@subcategory_ids = DistributedCache.new("subcategory_ids")

  def self.subcategory_ids(category_id)
    @@subcategory_ids.defer_get_set(category_id.to_s) do
      sql = <<~SQL
            WITH RECURSIVE subcategories AS (
                SELECT :category_id id, 1 depth
                UNION
                SELECT categories.id, (subcategories.depth + 1) depth
                FROM categories
                JOIN subcategories ON subcategories.id = categories.parent_category_id
                WHERE subcategories.depth < :max_category_nesting
            )
            SELECT id FROM subcategories
          SQL
      DB.query_single(
        sql,
        category_id: category_id,
        max_category_nesting: SiteSetting.max_category_nesting,
      )
    end
  end

  def self.clear_subcategory_ids
    @@subcategory_ids.clear
  end

  def clear_subcategory_ids
    Category.clear_subcategory_ids
  end

  def top_level?
    parent_category_id.nil?
  end

  def self.scoped_to_permissions(guardian, permission_types, managers: true)
    if guardian.try(:is_admin?)
      all
    elsif !guardian || guardian.anonymous?
      if permission_types.include?(:readonly)
        where("NOT categories.read_restricted")
      else
        where("1 = 0")
      end
    else
      permissions = permission_types.map { |p| CategoryGroup.permission_types[p] }
      # Scoped managers participate in the categories they manage like staff do,
      # without needing a category group. Only creation scopes are widened, and
      # callers guarding boundary-crossing actions can opt out with managers: false.
      managed_ids =
        if managers &&
             (permission_types & (TOPIC_CREATION_PERMISSIONS | POST_CREATION_PERMISSIONS)).any?
          guardian.category_private_space_manage_ids
        else
          []
        end
      where(
        "(:staged AND LENGTH(COALESCE(email_in, '')) > 0 AND email_in_allow_strangers)
          OR (NOT categories.read_restricted
              AND categories.id NOT IN (SELECT category_id FROM category_groups))
          OR categories.id IN (
                SELECT category_id
                  FROM category_groups
                 WHERE permission_type IN (:permissions)
                   AND (group_id = :everyone
                        OR group_id = :logged_in_users
                        OR group_id IN (SELECT group_id FROM group_users WHERE user_id = :user_id))
             )
          OR categories.id IN (:managed_ids)",
        staged: guardian.is_staged?,
        permissions: permissions,
        user_id: guardian.user.id,
        everyone: Group::AUTO_GROUPS[:everyone],
        logged_in_users: Group::AUTO_GROUPS[:logged_in_users],
        managed_ids: managed_ids.presence || [-1],
      )
    end
  end

  def self.update_stats
    topics_with_post_count =
      Topic
        .select("topics.category_id, COUNT(*) topic_count, SUM(topics.posts_count) post_count")
        .where(
          "topics.id NOT IN (select cc.topic_id from categories cc WHERE topic_id IS NOT NULL)",
        )
        .group("topics.category_id")
        .visible
        .to_sql

    DB.exec <<~SQL
      UPDATE categories c
         SET topic_count = COALESCE(x.topic_count, 0),
             post_count = COALESCE(x.post_count, 0)
        FROM (
              SELECT ccc.id as category_id, stats.topic_count, stats.post_count
              FROM categories ccc
              LEFT JOIN (#{topics_with_post_count}) stats
              ON stats.category_id = ccc.id
             ) x
       WHERE x.category_id = c.id
         AND (c.topic_count <> COALESCE(x.topic_count, 0) OR c.post_count <> COALESCE(x.post_count, 0))
    SQL

    Category.find_each do |c|
      topics = c.topics.visible
      topics = topics.where.not(id: c.topic_id) if c.topic_id

      # Combine time-based topic counts into a single query
      topic_counts = DB.query_single(<<~SQL, category_id: c.id, topic_id: c.topic_id)
        SELECT
          COUNT(*) FILTER (WHERE created_at >= NOW() - INTERVAL '1 year') AS year,
          COUNT(*) FILTER (WHERE created_at >= NOW() - INTERVAL '1 month') AS month,
          COUNT(*) FILTER (WHERE created_at >= NOW() - INTERVAL '1 week') AS week,
          COUNT(*) FILTER (WHERE created_at >= NOW() - INTERVAL '1 day') AS day
        FROM topics
        WHERE category_id = :category_id
          AND visible = true
          AND deleted_at IS NULL
          #{c.topic_id ? "AND id != :topic_id" : ""}
      SQL

      c.topics_year = topic_counts[0]
      c.topics_month = topic_counts[1]
      c.topics_week = topic_counts[2]
      c.topics_day = topic_counts[3]

      # Combine time-based post counts into a single query
      post_counts = DB.query_single(<<~SQL, category_id: c.id, topic_id: c.topic_id)
        SELECT
          COUNT(*) FILTER (WHERE posts.created_at >= NOW() - INTERVAL '1 year') AS year,
          COUNT(*) FILTER (WHERE posts.created_at >= NOW() - INTERVAL '1 month') AS month,
          COUNT(*) FILTER (WHERE posts.created_at >= NOW() - INTERVAL '1 week') AS week,
          COUNT(*) FILTER (WHERE posts.created_at >= NOW() - INTERVAL '1 day') AS day
        FROM posts
        INNER JOIN topics ON topics.id = posts.topic_id
        WHERE topics.category_id = :category_id
          AND topics.visible = true
          AND posts.deleted_at IS NULL
          AND posts.user_deleted = false
          AND posts.post_type <> #{Post.types[:small_action]}
          #{c.topic_id ? "AND topics.id != :topic_id" : ""}
      SQL

      c.posts_year = post_counts[0]
      c.posts_month = post_counts[1]
      c.posts_week = post_counts[2]
      c.posts_day = post_counts[3]

      c.save if c.changed?
    end
  end

  def visible_posts
    query =
      Post
        .joins(:topic)
        .where(["topics.category_id = ?", id])
        .where("topics.visible = true")
        .where("posts.deleted_at IS NULL")
        .where("posts.user_deleted = false")
    topic_id ? query.where.not(topics: { id: topic_id }) : query
  end

  # Internal: Generate the text of post prompting to enter category description.
  def self.post_template(locale: I18n.locale)
    I18n.t(
      "category.post_template",
      locale:,
      replace_paragraph: I18n.t("category.replace_paragraph", locale:),
    )
  end

  def create_category_definition
    return unless description_mode_topic?
    return if skip_category_definition || custom_fields[SKIP_DEFINITION_CUSTOM_FIELD]

    Topic.transaction do
      t =
        Topic.new(
          title: I18n.t("category.topic_prefix", category: name),
          user: user,
          pinned_at: Time.now,
          category_id: id,
        )
      t.skip_callbacks = true
      t.ignore_category_auto_close = true
      t.delete_topic_timer(TopicTimer.types[:close])
      t.save!(validate: false)
      update_column(:topic_id, t.id)
      post = t.posts.build(raw: description || post_template, user: user)
      if description.nil?
        post.custom_fields[Post::CATEGORY_DESCRIPTION_PROMPT_PREFIX] = post.raw.lstrip[..50]
      end
      post.save!(validate: false)
      update_column(:description, post.cooked) if description.present?

      t
    end
  end

  def normalize_simple_description
    if will_save_change_to_description? && !will_save_change_to_simple_description?
      self.simple_description = description
    end
  end

  def cook_simple_description
    unless will_save_change_to_simple_description? || will_save_change_to_description_mode? ||
             will_save_change_to_description?
      return
    end

    self.description = simple_description.presence&.then { |raw| PrettyText.cook(raw) }
  end

  def update_category_definition
    if saved_change_to_description_mode?
      definition = topic
      topic_mode = description_mode_topic?
      if definition
        actor = acting_user || Discourse.system_user
        if definition.visible? != topic_mode
          definition.update_status("visible", topic_mode, actor, silent: true)
        end
        if definition.pinned_at.present? != topic_mode
          definition.update_status("pinned", topic_mode, actor, silent: true)
        end
      end
      return unless topic_mode

      if (post = definition&.first_post)
        update_column(:description, post.category_description_from_cooked)
      else
        update_column(:description, nil)
        create_category_definition
      end
    elsif description_mode_topic? && saved_change_to_description?
      revise_category_definition
    end
  end

  def revise_category_definition
    return if skip_category_definition
    return if topic.blank? || topic.first_post.blank?

    # NOTE: Revising the first post will also update the category description,
    # see PostRevisor#update_category_description
    topic.first_post.revise(
      user,
      { raw: description },
      skip_validations: true,
      skip_category_description_event: true,
    )
  end

  def trash_category_definition
    return if topic.blank?

    topic.first_post&.trash!
    topic.trash!
    Topic.reset_highest(topic.id)
  end

  def clear_related_site_settings
    SiteSetting.general_category_id = -1 if id == SiteSetting.general_category_id
  end

  def topic_url
    return if topic_id.blank?

    if has_attribute?("topic_slug")
      Topic.relative_url(topic_id, self[:topic_slug])
    else
      topic_only_relative_url.try(:relative_url)
    end
  end

  def self.first_paragraph_description(cooked)
    doc = Nokogiri::HTML5.fragment(cooked)
    doc.css("img").remove
    doc.css("p").first&.inner_html&.strip
  end

  def description_text
    return nil unless description

    @@cache_text ||= LruRedux::ThreadSafeCache.new(1000)
    @@cache_text.getset(description) do
      ERB::Util.html_escape(plain_text_description.to_s).html_safe
    end
  end

  def plain_text_description
    return nil unless description

    @@cache_plain_text ||= LruRedux::ThreadSafeCache.new(1000)
    @@cache_plain_text
      .getset(description) { Nokogiri::HTML5.fragment(description).text.strip }
      .presence
  end

  def description_excerpt
    return nil unless description

    @@cache_excerpt ||= LruRedux::ThreadSafeCache.new(1000)
    @@cache_excerpt.getset(description) { PrettyText.excerpt(description, 300) }
  end

  def access_category_via_group
    Group
      .joins(:category_groups)
      .where("category_groups.category_id = ?", id)
      .where("groups.public_admission OR groups.allow_membership_requests")
      .order(:allow_membership_requests)
      .first
  end

  def duplicate_slug?
    Category.where(slug: slug, parent_category_id: parent_category_id).where.not(id: id).any?
  end

  def ensure_slug
    return if name.blank?

    name.strip!

    if slug.present?
      # if we don't unescape it first we strip the % from the encoded version
      slug = SiteSetting.slug_generation_method == "encoded" ? CGI.unescape(self.slug) : self.slug
      self.slug = Slug.for(slug, "", method: :encoded)

      if self.slug.blank?
        errors.add(:slug, :invalid)
      elsif SiteSetting.slug_generation_method == "ascii" && !CGI.unescape(self.slug).ascii_only?
        errors.add(:slug, I18n.t("category.errors.slug_contains_non_ascii_chars"))
      elsif duplicate_slug?
        errors.add(:slug, I18n.t("category.errors.is_already_in_use"))
      end
    else
      # auto slug
      self.slug = Slug.for(name, "")
      self.slug = "" if duplicate_slug?
    end

    # only allow to use category itself id.
    match_id = /\A(\d+)-category/.match(self.slug)
    if match_id.present?
      errors.add(:slug, :invalid) if new_record? || (match_id[1] != id.to_s)
    end
  end

  def slug_for_url
    slug.presence || "#{id}-category"
  end

  def publish_category
    return if skip_publish

    if read_restricted
      group_ids = groups.pluck(:id)

      if group_ids.present?
        MessageBus.publish(
          "/categories",
          { categories: ActiveModel::ArraySerializer.new([self]).as_json },
          group_ids: group_ids,
        )
      end
    else
      MessageBus.publish(
        "/categories",
        { categories: ActiveModel::ArraySerializer.new([self]).as_json },
      )
    end
  end

  def remove_site_settings
    SiteSetting.all_settings.each do |s|
      SiteSetting.set(s[:setting], "") if s[:type] == "category" && s[:value].to_i == id
    end
  end

  def publish_category_deletion
    MessageBus.publish("/categories", deleted_categories: [id])
  end

  # This is used in a validation so has to produce accurate results before the
  # record has been saved
  def height_of_ancestors(max_height = SiteSetting.max_category_nesting)
    parent_id = parent_category_id

    return max_height if parent_id == id

    DB.query(<<~SQL, id: id, parent_id: parent_id, max_height: max_height)[0].max
      WITH RECURSIVE ancestors(parent_category_id, height) AS (
        SELECT :parent_id :: integer, 0

        UNION ALL

        SELECT
          categories.parent_category_id,
          CASE
            WHEN categories.parent_category_id = :id THEN :max_height
            ELSE ancestors.height + 1
          END
        FROM categories, ancestors
        WHERE categories.id = ancestors.parent_category_id
        AND ancestors.height < :max_height
      )

      SELECT max(height) FROM ancestors
    SQL
  end

  # This is used in a validation so has to produce accurate results before the
  # record has been saved
  def depth_of_descendants(max_depth = SiteSetting.max_category_nesting)
    parent_id = parent_category_id

    return max_depth if parent_id == id

    DB.query(<<~SQL, id: id, parent_id: parent_id, max_depth: max_depth)[0].max
      WITH RECURSIVE descendants(id, depth) AS (
        SELECT :id :: integer, 0

        UNION ALL

        SELECT
          categories.id,
          CASE
            WHEN categories.id = :parent_id THEN :max_depth
            ELSE descendants.depth + 1
          END
        FROM categories, descendants
        WHERE categories.parent_category_id = descendants.id
        AND descendants.depth < :max_depth
      )

      SELECT max(depth) FROM descendants
    SQL
  end

  def parent_category_validator
    if parent_category_id
      if parent_category.blank?
        errors.add(:base, I18n.t("category.errors.not_found"))
        return
      end

      errors.add(:base, I18n.t("category.errors.uncategorized_parent")) if uncategorized?

      errors.add(:base, I18n.t("category.errors.self_parent")) if parent_category_id == id

      total_depth = height_of_ancestors + 1 + depth_of_descendants
      if total_depth > SiteSetting.max_category_nesting
        errors.add(:base, I18n.t("category.errors.depth"))
      end
    end
  end

  def group_names=(names)
    # this line bothers me, destroying in AR can not seem to be queued, thinking of extending it
    category_groups.destroy_all unless new_record?
    ids = Group.where(name: names.split(",")).pluck(:id)
    ids.each { |id| category_groups.build(group_id: id) }
  end

  # will reset permission on a topic to a particular
  # set.
  #
  # Available permissions are, :full, :create_post, :readonly
  #   hash can be:
  #
  # :everyone => :full - everyone has everything
  # :everyone => :readonly, :staff => :full
  # 7 => 1  # you can pass a group_id and permission id
  def set_permissions(permissions)
    self.read_restricted, @permissions = Category.resolve_permissions(permissions)

    # Ideally we can just call .clear here, but it runs SQL, we only want to run it
    # on save.
  end

  def permissions=(permissions)
    set_permissions(permissions)
  end

  def permissions_params
    hash = {}
    category_groups
      .includes(:group)
      .each do |category_group|
        if category_group.group.present?
          hash[category_group.group_name] = category_group.permission_type
        end
      end
    hash
  end

  def apply_permissions
    if @permissions
      # Concurrent replacements would each miss the other's rows and leave both sets.
      Category.lock.where(id:).pick(:id) if persisted?
      category_groups.destroy_all
      @permissions.each do |group_id, permission_type|
        category_groups.build(group_id: group_id, permission_type: permission_type)
      end
      @permissions = nil
    end
  end

  def self.resolve_permissions(permissions)
    read_restricted = true

    everyone = Group::AUTO_GROUPS[:everyone]
    full = CategoryGroup.permission_types[:full]

    mapped =
      permissions.map do |group, permission|
        group_id = Group.group_id_from_param(group)
        permission = CategoryGroup.permission_types[permission] unless permission.is_a?(Integer)

        [group_id, permission]
      end

    mapped.each do |group, permission|
      return false, [] if group == everyone && permission == full

      read_restricted = false if group == everyone
    end

    [read_restricted, mapped]
  end

  def auto_bump_limiter
    return nil if num_auto_bump_daily.to_i == 0
    RateLimiter.new(nil, "auto_bump_limit_#{id}", 1, 1.day.to_i / num_auto_bump_daily.to_i)
  end

  def clear_auto_bump_cache!
    auto_bump_limiter&.clear!
  end

  def self.auto_bump_topic!
    Category
      .joins(:category_setting)
      .where("category_settings.num_auto_bump_daily > 0")
      .shuffle
      .any?(&:auto_bump_topic!)
  end

  # will automatically bump a single topic
  # if number of automatically bumped topics is smaller than threshold
  def auto_bump_topic!
    return false if num_auto_bump_daily.to_i == 0

    limiter = auto_bump_limiter
    return false if !limiter.can_perform?

    filters = []
    DiscourseEvent.trigger(:filter_auto_bump_topics, self, filters)

    relation = Topic

    filters.each { |filter| relation = filter.call(relation) } if filters.length > 0

    topic =
      relation
        .visible
        .listable_topics
        .exclude_scheduled_bump_topics
        .where(category_id: id)
        .where.not(id: topic_id)
        .where("bumped_at < ?", (auto_bump_cooldown_days || 1).days.ago)
        .where("pinned_at IS NULL AND NOT closed AND NOT archived")
        .order("bumped_at ASC")
        .limit(1)
        .first

    if topic
      topic.add_small_action(Discourse.system_user, "autobumped", nil, bump: true)
      limiter.performed!
      true
    else
      false
    end
  end

  def allowed_tags=(tag_names_arg)
    DiscourseTagging.add_or_create_tags_by_name(self, tag_names_arg, unlimited: true)
  end

  def allowed_tag_groups=(group_names)
    self.tag_groups = TagGroup.where(name: group_names).all.to_a
  end

  def required_tag_groups=(required_groups)
    map =
      Array(required_groups)
        .map
        .with_index { |rg, i| [rg["name"], { min_count: rg["min_count"].to_i, order: i }] }
        .to_h
    tag_groups = TagGroup.where(name: map.keys)

    self.category_required_tag_groups =
      tag_groups
        .map do |tag_group|
          attrs = map[tag_group.name]
          CategoryRequiredTagGroup.new(tag_group: tag_group, **attrs)
        end
        .sort_by(&:order)
  end

  def downcase_email
    self.email_in = (email_in || "").strip.downcase.presence
  end

  def email_in_validator
    return if email_in.blank?
    email_in
      .split("|")
      .each do |email|
        escaped = Rack::Utils.escape_html(email)
        if !Email.is_valid?(email)
          errors.add(:base, I18n.t("category.errors.invalid_email_in", email: escaped))
        elsif group = Group.find_by_email(email)
          errors.add(
            :base,
            I18n.t(
              "category.errors.email_already_used_in_group",
              email: escaped,
              group_name: Rack::Utils.escape_html(group.name),
            ),
          )
        elsif category = Category.where.not(id: id).find_by_email(email)
          errors.add(
            :base,
            I18n.t(
              "category.errors.email_already_used_in_category",
              email: escaped,
              category_name: Rack::Utils.escape_html(category.name),
            ),
          )
        end
      end
  end

  def downcase_name
    self.name_lower = name.downcase if name
  end

  def visible_group_names(user)
    groups.visible_groups(user)
  end

  def secure_group_ids
    groups.pluck("groups.id") if read_restricted?
  end

  def update_latest
    latest_post_id =
      Post
        .order("posts.created_at desc")
        .where("NOT hidden")
        .joins("join topics on topics.id = topic_id")
        .where("topics.category_id = :id", id: id)
        .limit(1)
        .pluck("posts.id")
        .first

    latest_topic_id =
      Topic
        .order("topics.created_at desc")
        .where("visible")
        .where("topics.category_id = :id", id: id)
        .limit(1)
        .pluck("topics.id")
        .first

    update(latest_topic_id: latest_topic_id, latest_post_id: latest_post_id)
  end

  def self.query_parent_category(parent_slug)
    encoded_parent_slug = CGI.escape(parent_slug) if SiteSetting.slug_generation_method == "encoded"
    where(slug: encoded_parent_slug || parent_slug, parent_category_id: nil).pick(:id) ||
      where(id: parent_slug.to_i).pick(:id)
  end

  def self.query_category(slug_or_id, parent_category_id)
    encoded_slug_or_id = CGI.escape(slug_or_id) if SiteSetting.slug_generation_method == "encoded"
    where(slug: encoded_slug_or_id || slug_or_id, parent_category_id: parent_category_id).first ||
      where(id: slug_or_id.to_i, parent_category_id: parent_category_id).first
  end

  def self.find_by_email(email)
    where("string_to_array(email_in, '|') @> ARRAY[?]", Email.downcase(email)).first
  end

  def has_children?
    return @has_children if defined?(@has_children)
    @has_children = id && Category.where(parent_category_id: id).exists?
  end

  def uncategorized?
    id == SiteSetting.uncategorized_category_id
  end

  def seeded?
    [
      SiteSetting.general_category_id,
      SiteSetting.meta_category_id,
      SiteSetting.staff_category_id,
      SiteSetting.uncategorized_category_id,
    ].include? id
  end

  # Seeding resets these categories' permissions on every migration, so edits would be lost.
  def special?
    [
      SiteSetting.meta_category_id,
      SiteSetting.staff_category_id,
      SiteSetting.uncategorized_category_id,
    ].include? id
  end

  def full_slug(separator = "-")
    start_idx = "#{Discourse.base_path}/c/".size
    url[start_idx..-1].gsub("/") { separator }
  end

  @@url_cache = DistributedCache.new("category_url")

  def clear_url_cache
    @@url_cache.clear
  end

  def url
    @@url_cache.defer_get_set(id.to_s) { "#{Discourse.base_path}/c/#{slug_path.join("/")}/#{id}" }
  end

  def slug_url_without_id
    "#{Discourse.base_path}/c/#{slug_path.join("/")}"
  end

  alias_method :relative_url, :url

  # If the name changes, try and update the category definition topic too if it's an exact match
  def rename_category_definition
    return if topic.blank?
    old_name = saved_changes.transform_values(&:first)["name"]
    if topic.title == I18n.t("category.topic_prefix", category: old_name)
      topic.update_attribute(:title, I18n.t("category.topic_prefix", category: name))
    end
  end

  def create_category_permalink
    old_slug = saved_changes.transform_values(&:first)["slug"]

    url = +"#{Discourse.base_path}/c"
    url << "/#{parent_category.slug_path.join("/")}" if parent_category_id
    url << "/#{old_slug}/#{id}"
    url = Permalink.normalize_url(url)

    if Permalink.where(url: url).exists?
      Permalink.where(url: url).update_all(category_id: id)
    else
      Permalink.create(url: url, category_id: id)
    end
  end

  def delete_category_permalink
    permalink = Permalink.find_by_url("c/#{slug_path.join("/")}")
    permalink.destroy if permalink
  end

  def publish_discourse_stylesheet
    Stylesheet::Manager.cache.clear
  end

  def index_search
    Jobs.enqueue(
      :index_category_for_search,
      category_id: id,
      force: saved_change_to_attribute?(:name),
    )
  end

  def moderating_group_ids
    category_moderation_groups.pluck(:group_id)
  end

  # Category ACLs are owned exclusively by the system user.
  def self.exclusive_acl_owner_user_ids
    [Discourse::SYSTEM_USER_ID]
  end

  def self.mandatory_acl
    return [] if !SiteSetting.enable_category_moderation_acl

    [
      {
        type: :group,
        id: Group::AUTO_GROUPS[:admins],
        permission: ACL_PERMISSIONS.manage_private_spaces,
      },
    ]
  end

  # Automatic groups other than the staff ones are too broad to moderate a
  # category (trust_level_0 alone is every user), so only staff groups and
  # custom groups can receive a grant.
  def self.banned_acl
    (Group::AUTO_GROUPS.keys - Group::STAFF_GROUPS)
      .product([ACL_PERMISSIONS.moderate, ACL_PERMISSIONS.manage_private_spaces])
      .map { |group, permission| { type: :group, id: Group::AUTO_GROUPS[group], permission: } }
  end

  def self.find_by_slug_path(slug_path)
    return nil if slug_path.empty?
    return nil if slug_path.size > SiteSetting.max_category_nesting

    slug_path.map! { |slug| CGI.escape(slug.downcase) }

    query =
      slug_path.inject(nil) do |parent_id, slug|
        category = Category.where(slug: slug, parent_category_id: parent_id)

        if match_id = /\A(\d+)-category/.match(slug).presence
          category = category.or(Category.where(id: match_id[1], parent_category_id: parent_id))
        end

        category.select(:id)
      end

    Category.find_by_id(query)
  end

  def self.find_by_slug_path_with_id(slug_path_with_id)
    slug_path = slug_path_with_id.split("/")

    if slug_path.last =~ /\A\d+\Z/
      id = slug_path.pop.to_i
      Category.find_by_id(id)
    else
      Category.find_by_slug_path(slug_path)
    end
  end

  def self.find_by_slug(category_slug, parent_category_slug = nil)
    return nil if category_slug.nil?

    find_by_slug_path([parent_category_slug, category_slug].compact)
  end

  def subcategory_list_includes_topics?
    subcategory_list_style.to_s.end_with?("with_featured_topics")
  end

  %i[category_created category_updated category_destroyed].each do |event|
    define_method("trigger_#{event}_event") do
      DiscourseEvent.trigger(event, self)
      true
    end
  end

  def pseudogroup_permissions_validator
    return if !@permissions

    if @permissions.any? { |group_id, _permission|
         group_id == Group::AUTO_GROUPS[:anonymous_users]
       }
      errors.add(:base, I18n.t("category.errors.anonymous_permissions_not_supported"))
    end
  end

  def permissions_compatibility_validator
    # when saving subcategories
    if (@permissions || parent_category_id_changed?) && parent_category_id.present?
      return if parent_category.blank? || parent_category.category_groups.empty?

      parent_permissions = parent_category.category_groups.pluck(:group_id, :permission_type)
      child_permissions =
        @permissions ||
          category_groups.map { |permission| [permission.group_id, permission.permission_type] }
      if child_permissions.empty?
        child_permissions = [[Group[:everyone].id, CategoryGroup.permission_types[:full]]]
      end
      check_permissions_compatibility(parent_permissions, child_permissions)

      # when saving parent category
    elsif @permissions && subcategories.present?
      return if @permissions.empty?

      parent_permissions = @permissions
      child_permissions = subcategories_permissions.uniq

      check_permissions_compatibility(parent_permissions, child_permissions)
    end
  end

  def special_category_permissions_validator
    return if !@permissions || !special?

    current_permissions = category_groups.pluck(:group_id, :permission_type)
    return if !read_restricted_changed? && @permissions.sort == current_permissions.sort

    errors.add(:base, I18n.t("category.errors.special_category_permissions"))
  end

  def self.ensure_consistency!
    sql = <<~SQL
      SELECT t.id FROM topics t
      JOIN categories c ON c.topic_id = t.id
      LEFT JOIN posts p ON p.topic_id = t.id AND p.post_number = 1
      WHERE p.id IS NULL
    SQL

    DB.query_single(sql).each { |id| Topic.with_deleted.find_by(id: id).destroy! }

    sql = <<~SQL
      UPDATE categories c
      SET topic_id = NULL
      WHERE c.id IN (
        SELECT c2.id FROM categories c2
        LEFT JOIN topics t ON t.id = c2.topic_id AND t.deleted_at IS NULL
        WHERE t.id IS NULL AND c2.topic_id IS NOT NULL
      )
    SQL

    DB.exec(sql)

    Category
      .joins("LEFT JOIN topics ON categories.topic_id = topics.id AND topics.deleted_at IS NULL")
      .where(description_mode: :topic)
      .where.not(id: SiteSetting.uncategorized_category_id)
      .where(topics: { id: nil })
      .find_each { |category| category.create_category_definition }
  end

  def self.hashtag_ref_from(slug:, parent_category_id:)
    parent_slug = Category.where(id: parent_category_id).pick(:slug) if parent_category_id.present?
    [parent_slug, slug].compact.join(Category::SLUG_REF_SEPARATOR)
  end

  def slug_path(parent_ids = Set.new)
    if parent_category_id.present?
      if parent_ids.add?(parent_category_id)
        parent_category.slug_path(parent_ids) << slug_for_url
      else
        []
      end
    else
      [slug_for_url]
    end
  end

  def slug_ref(depth: 1)
    if parent_category_id.present?
      built_ref = [slug]
      parent = parent_category
      while parent.present? && (built_ref.length < depth + 1)
        built_ref << parent.slug
        parent = parent.parent_category
      end
      built_ref.reverse.join(Category::SLUG_REF_SEPARATOR)
    else
      slug
    end
  end

  def saved_change_to_hashtag_ref?
    saved_change_to_slug? || saved_change_to_parent_category_id?
  end

  def enqueue_upload_security_updates
    Jobs.enqueue(:update_category_upload_security, category_id: id)
  end

  def enqueue_category_hashtag_remap
    old_slug = saved_change_to_slug? ? slug_before_last_save : slug
    old_parent_category_id =
      if saved_change_to_parent_category_id?
        parent_category_id_before_last_save
      else
        parent_category_id
      end

    type = CategoryHashtagDataSource.type
    remaps = [
      {
        type:,
        id:,
        old_ref:
          Category.hashtag_ref_from(slug: old_slug, parent_category_id: old_parent_category_id),
      },
    ]

    if saved_change_to_slug?
      remaps +=
        subcategories
          .pluck(:id, :slug)
          .map do |sub_id, sub_slug|
            { type:, id: sub_id, old_ref: [old_slug, sub_slug].join(Category::SLUG_REF_SEPARATOR) }
          end
    end

    HashtagRemapper.enqueue(remaps)
  end

  def cannot_delete_reason
    return I18n.t("category.cannot_delete.uncategorized") if uncategorized?
    return I18n.t("category.cannot_delete.has_subcategories") if has_children?

    if topic_count != 0
      oldest_topic = topics.where.not(id: topic_id).order("created_at ASC").limit(1).first
      if oldest_topic
        I18n.t(
          "category.cannot_delete.topic_exists",
          count: topic_count,
          topic_link: "<a href=\"#{oldest_topic.url}\">#{CGI.escapeHTML(oldest_topic.title)}</a>",
        )
      else
        # This is a weird case, probably indicating a bug.
        I18n.t("category.cannot_delete.topic_exists_no_oldest", count: topic_count)
      end
    end
  end

  def has_restricted_tags?
    tags.count > 0 || tag_groups.count > 0
  end

  def category_localizations=(localizations_params)
    return self.category_localizations_attributes = localizations_params unless persisted?

    incoming_ids = localizations_params.map { |loc| loc["id"] }
    category_localizations
      .where.not(id: incoming_ids)
      .select(:id)
      .each { |record| localizations_params << { "id" => record.id, "_destroy" => true } }

    self.category_localizations_attributes = localizations_params
  end

  private

  def run_plugin_category_update_param_callbacks
    DiscoursePluginRegistry.category_update_param_with_callback.each do |param_name, opts|
      next if !opts[:plugin].enabled?
      next if !instance_variable_defined?(:"@#{param_name}_callback_value")

      value = instance_variable_get(:"@#{param_name}_callback_value")
      begin
        opts[:callback].call(self, value)
      ensure
        if instance_variable_defined?(:"@#{param_name}_callback_value")
          remove_instance_variable(:"@#{param_name}_callback_value")
        end
      end
    end
  end

  def ensure_category_setting
    build_category_setting if category_setting.blank?
  end

  def normalize_default_top_period
    self.default_top_period = nil if TopTopic.periods.exclude?(default_top_period&.to_sym)
  end

  def normalize_minimum_required_tags
    self.minimum_required_tags = 0 if minimum_required_tags.blank?
  end

  def group_based_posting_review_mode?(post_type)
    mode = category_setting&.public_send(:"#{post_type}_posting_review_mode")
    CategorySetting::GROUP_BASED_MODES.include?(mode)
  end

  def posting_review_groups_validator
    %i[topic reply].each do |post_type|
      next unless group_based_posting_review_mode?(post_type)

      group_ids = public_send(:"#{post_type}_posting_review_group_ids")
      if group_ids.blank?
        errors.add(
          :base,
          I18n.t(
            "category.errors.groups_required_for_mode",
            setting: "#{post_type}_posting_review_mode",
          ),
        )
      end
    end
  end

  def clear_posting_review_groups_for_non_group_modes
    %i[topic reply].each do |post_type|
      unless group_based_posting_review_mode?(post_type)
        public_send(:"#{post_type}_posting_review_group_ids=", [])
      end
    end
  end

  def check_permissions_compatibility(parent_permissions, child_permissions)
    parent_groups = parent_permissions.map(&:first)

    return if parent_groups.include?(Group[:everyone].id)

    child_groups = child_permissions.map(&:first)
    if parent_groups.include?(Group::AUTO_GROUPS[:logged_in_users])
      child_groups &= Group::AUTO_GROUPS.values_at(:everyone, :anonymous_users)
    end

    only_subcategory_groups = child_groups - parent_groups

    if only_subcategory_groups.present?
      group_names = Group.where(id: only_subcategory_groups).pluck(:name).join(", ")
      errors.add(:base, I18n.t("category.errors.permission_conflict", group_names: group_names))
    end
  end

  def subcategories_permissions
    everyone = Group[:everyone].id
    full = CategoryGroup.permission_types[:full]

    result = DB.query(<<-SQL, id: id, everyone: everyone, full: full)
        SELECT category_groups.group_id, category_groups.permission_type
        FROM categories, category_groups
        WHERE categories.parent_category_id = :id
        AND categories.id = category_groups.category_id
        UNION
        SELECT :everyone, :full
        FROM categories
        WHERE categories.parent_category_id = :id
        AND (
          SELECT DISTINCT 1
          FROM category_groups
          WHERE category_groups.category_id = categories.id
        ) IS NULL
      SQL

    result.map { |row| [row.group_id, row.permission_type] }
  end

  def clear_page_not_found_topics_cache
    Topic.clear_page_not_found_topics_cache!
    DB.after_commit { Topic.clear_page_not_found_topics_cache! }
  end

  def clear_site_cache
    if saved_change_to_description? || saved_change_to_description_mode? || saved_change_to_locale?
      Site.clear_category_localization_cache
    else
      Site.clear_cache
    end
  end

  def on_custom_fields_change
    clear_site_cache
  end
end

# == Schema Information
#
# Table name: categories
#
#  id                                        :integer          not null, primary key
#  all_topics_wiki                           :boolean          default(FALSE), not null
#  allow_badges                              :boolean          default(TRUE), not null
#  allow_global_tags                         :boolean          default(FALSE), not null
#  allow_unlimited_owner_edits_on_first_post :boolean          default(FALSE), not null
#  auto_close_based_on_last_post             :boolean          default(FALSE)
#  auto_close_hours                          :float
#  color                                     :string(6)        default("0088CC"), not null
#  contains_messages                         :boolean
#  default_list_filter                       :string(20)       default("all")
#  default_slow_mode_seconds                 :integer
#  default_top_period                        :string(20)       default("all")
#  default_view                              :string(50)
#  description                               :text
#  description_mode                          :integer          default("topic"), not null
#  email_in                                  :string
#  email_in_allow_strangers                  :boolean          default(FALSE)
#  emoji                                     :string
#  icon                                      :string
#  locale                                    :string(20)
#  mailinglist_mirror                        :boolean          default(FALSE), not null
#  minimum_required_tags                     :integer          default(0), not null
#  name                                      :string(50)       not null
#  name_lower                                :string(50)       not null
#  navigate_to_first_post_after_read         :boolean          default(FALSE), not null
#  num_featured_topics                       :integer          default(3)
#  position                                  :integer
#  post_count                                :integer          default(0), not null
#  posts_day                                 :integer          default(0)
#  posts_month                               :integer          default(0)
#  posts_week                                :integer          default(0)
#  posts_year                                :integer          default(0)
#  read_only_banner                          :string
#  read_restricted                           :boolean          default(FALSE), not null
#  search_priority                           :integer          default(0)
#  show_subcategory_list                     :boolean          default(FALSE)
#  simple_description                        :text
#  slug                                      :string           not null
#  sort_ascending                            :boolean
#  sort_order                                :string
#  style_type                                :integer          default("square"), not null
#  subcategory_list_style                    :string(50)       default("rows_with_featured_topics")
#  text_color                                :string(6)        default("FFFFFF"), not null
#  topic_count                               :integer          default(0), not null
#  topic_featured_link_allowed               :boolean          default(TRUE)
#  topic_template                            :text
#  topic_title_placeholder                   :string
#  topics_day                                :integer          default(0)
#  topics_month                              :integer          default(0)
#  topics_week                               :integer          default(0)
#  topics_year                               :integer          default(0)
#  created_at                                :datetime         not null
#  updated_at                                :datetime         not null
#  latest_post_id                            :integer
#  latest_topic_id                           :integer
#  parent_category_id                        :integer
#  topic_id                                  :integer
#  uploaded_background_dark_id               :integer
#  uploaded_background_id                    :integer
#  uploaded_logo_dark_id                     :integer
#  uploaded_logo_id                          :integer
#  user_id                                   :integer          not null
#
# Indexes
#
#  index_categories_on_email_in                (email_in) UNIQUE
#  index_categories_on_reviewable_by_group_id  (reviewable_by_group_id)
#  index_categories_on_search_priority         (search_priority)
#  index_categories_on_topic_count             (topic_count)
#  unique_index_categories_on_name             (COALESCE(parent_category_id, '-1'::integer), name) UNIQUE
#  unique_index_categories_on_slug             (COALESCE(parent_category_id, '-1'::integer), lower((slug)::text)) UNIQUE WHERE ((slug)::text <> ''::text)
#
