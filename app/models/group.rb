# frozen_string_literal: true

class Group < ActiveRecord::Base
  # NOTE (martin): Remove after 2026.02.0
  # and drop columns.
  self.ignored_columns += %w[
    imap_server
    imap_port
    imap_ssl
    imap_mailbox_name
    imap_uid_validity
    imap_last_uid
    imap_last_error
    imap_old_emails
    imap_new_emails
    imap_enabled
    imap_updated_at
    imap_updated_by_id
  ]
  # Maximum 255 characters including terminator.
  # https://datatracker.ietf.org/doc/html/rfc1035#section-2.3.4
  MAX_EMAIL_DOMAIN_LENGTH = 253
  RESERVED_NAMES = %w[by-id]
  FLAIR_ICON_REGEX = /\A(?:[\w.-]+|(?:far|fab|fas) fa-[\w.-]+)\z/
  FLAIR_COLOR_REGEX = /\A(?:\h{3}|\h{4}|\h{6}|\h{8})\z/

  include HasCustomFields
  include AnonCacheInvalidator
  include HasDestroyedWebHook
  include GlobalPath

  cattr_accessor :preloaded_custom_field_names
  self.preloaded_custom_field_names = Set.new

  has_many :category_groups, dependent: :destroy
  has_many :category_moderation_groups, dependent: :destroy
  has_many :category_posting_review_groups, dependent: :destroy
  has_many :group_users, dependent: :destroy
  has_many :group_requests, dependent: :destroy
  has_many :group_mentions, dependent: :destroy
  has_many :group_associated_groups, dependent: :destroy
  has_many :mcp_group_scopes, dependent: :destroy

  has_many :group_archived_messages, dependent: :destroy

  has_many :categories, through: :category_groups
  has_many :moderation_categories, through: :category_moderation_groups, source: :category
  has_many :users, through: :group_users
  has_many :human_users, -> { human_users }, through: :group_users, source: :user
  has_many :requesters, through: :group_requests, source: :user
  has_many :group_histories, dependent: :destroy
  has_many :group_category_notification_defaults, dependent: :destroy
  has_many :group_tag_notification_defaults, dependent: :destroy
  has_many :associated_groups, through: :group_associated_groups, dependent: :destroy

  belongs_to :flair_upload, class_name: "Upload"
  has_many :upload_references, as: :target, dependent: :destroy

  belongs_to :smtp_updated_by, class_name: "User"

  has_and_belongs_to_many :web_hooks

  before_save :downcase_incoming_email
  before_save :cook_bio

  before_destroy :cache_group_users_for_destroyed_event, prepend: true
  after_destroy :expire_cache
  after_destroy :clear_acls
  after_destroy :remove_from_topic_slow_modes
  after_save :destroy_deletions
  after_save :update_primary_group
  after_save :update_title

  after_save :enqueue_update_mentions_job,
             if: Proc.new { |g| g.name_before_last_save && g.saved_change_to_name? }

  after_save do
    if saved_change_to_flair_upload_id?
      UploadReference.ensure_exist!(upload_ids: [flair_upload_id], target: self)
    end
  end

  after_save :expire_cache

  after_commit :automatic_group_membership, on: %i[create update]
  after_commit :trigger_group_created_event, on: :create
  after_commit :trigger_group_updated_event, on: :update
  after_commit :trigger_group_destroyed_event, on: :destroy
  after_commit :set_default_notifications, on: %i[create update]

  def expire_cache
    ApplicationSerializer.expire_cache_fragment!("group_names")
    SvgSprite.expire_cache
  end

  def clear_acls
    Jobs.enqueue(:cleanup_acls_for_deleted, group_id: id)
  end

  def remove_from_topic_slow_modes
    TopicSlowMode.remove_group!(id)
  end

  validate :name_format_validator
  validates :name, presence: true
  validate :automatic_membership_email_domains_validator
  validate :incoming_email_validator
  validate :can_allow_membership_requests, if: :allow_membership_requests
  validate :validate_grant_trust_level, if: :will_save_change_to_grant_trust_level?
  validates :bio_raw, length: { maximum: 3000 }
  validates :membership_request_template, length: { maximum: 5000 }
  validates :full_name, length: { maximum: 100 }
  validates :flair_bg_color,
            format: {
              with: FLAIR_COLOR_REGEX,
            },
            allow_blank: true,
            if: :will_save_change_to_flair_bg_color?
  validates :flair_color,
            format: {
              with: FLAIR_COLOR_REGEX,
            },
            allow_blank: true,
            if: :will_save_change_to_flair_color?
  validates :flair_icon,
            format: {
              with: FLAIR_ICON_REGEX,
            },
            allow_blank: true,
            if: :will_save_change_to_flair_icon?
  validate :name_cannot_be_reserved

  AUTO_GROUPS = {
    everyone: 0,
    admins: 1,
    moderators: 2,
    staff: 3,
    anonymous_users: 4,
    logged_in_users: 5,
    trust_level_0: 10,
    trust_level_1: 11,
    trust_level_2: 12,
    trust_level_3: 13,
    trust_level_4: 14,
  }

  AUTO_GROUP_IDS = Hash[*AUTO_GROUPS.to_a.flatten.reverse]
  STAFF_GROUPS = %i[admins moderators staff]

  AUTO_GROUPS_ADD = "add"
  AUTO_GROUPS_REMOVE = "remove"

  SMTP_SETTING_ATTRIBUTES = %w[
    smtp_server
    smtp_port
    smtp_ssl_mode
    email_username
    email_password
    email_from_alias
  ]

  ALIAS_LEVELS = {
    nobody: 0,
    only_admins: 1,
    mods_and_admins: 2,
    members_mods_and_admins: 3,
    owners_mods_and_admins: 4,
    everyone: 99,
  }

  VALID_DOMAIN_REGEX = /\A[a-z0-9]+([\-\.]{1}[a-z0-9]+)*\.[a-z]{2,24}\Z/i

  def self.visibility_levels
    @visibility_levels ||= Enum.new(public: 0, logged_on_users: 1, members: 2, staff: 3, owners: 4)
  end

  def self.smtp_ssl_modes
    @smtp_ssl_modes ||= Enum.new(none: 0, ssl_tls: 1, starttls: 2)
  end

  def self.auto_groups_between(lower, upper)
    lower_group = Group::AUTO_GROUPS[lower.to_sym]
    upper_group = Group::AUTO_GROUPS[upper.to_sym]

    return [] if lower_group.blank? || upper_group.blank?

    (lower_group..upper_group).to_a &
      (
        AUTO_GROUPS.values -
          [
            Group::AUTO_GROUPS[:anonymous_users],
            Group::AUTO_GROUPS[:logged_in_users],
            Group::AUTO_GROUPS[:everyone],
          ]
      )
  end

  validates :mentionable_level, inclusion: { in: ALIAS_LEVELS.values }
  validates :messageable_level, inclusion: { in: ALIAS_LEVELS.values }

  scope :with_smtp_configured, -> { where(smtp_enabled: true) }

  scope :visible_groups,
        Proc.new { |user, order, opts|
          groups = self
          groups = groups.order(order) if order
          groups = groups.order("groups.name ASC") unless order&.include?("name")

          opts ||= {}

          if !opts[:include_pseudogroups]
            groups = groups.where("groups.id > 0") unless opts[:include_everyone]
            groups =
              groups.where(
                "groups.id NOT IN (:ids)",
                ids: [Group::AUTO_GROUPS[:anonymous_users], Group::AUTO_GROUPS[:logged_in_users]],
              )
          else
            groups = groups.where("groups.id > 0") unless opts[:include_everyone]
          end

          if !user&.admin
            is_staff = !!user&.staff?

            if user.blank?
              sql = "groups.visibility_level = :public"
            elsif is_staff
              sql = <<~SQL
                groups.visibility_level IN (:public, :logged_on_users, :members, :staff)
                OR
                groups.id IN (
                  SELECT g.id
                    FROM groups g
                    JOIN group_users gu ON gu.group_id = g.id
                    AND gu.user_id = :user_id
                    AND gu.owner
                  WHERE g.visibility_level = :owners
                )
              SQL
            else
              sql = <<~SQL
          groups.id IN (
            SELECT id
              FROM groups
            WHERE visibility_level IN (:public, :logged_on_users)

            UNION ALL

            SELECT g.id
              FROM groups g
              JOIN group_users gu ON gu.group_id = g.id AND gu.user_id = :user_id
            WHERE g.visibility_level = :members

            UNION ALL

            SELECT g.id
              FROM groups g
              JOIN group_users gu ON gu.group_id = g.id AND gu.user_id = :user_id AND gu.owner
            WHERE g.visibility_level IN (:staff, :owners)
          )
        SQL
            end

            params = Group.visibility_levels.to_h.merge(user_id: user&.id, is_staff: is_staff)
            groups = groups.where(sql, params)
          end

          groups
        }

  scope :members_visible_groups,
        Proc.new { |user, order, opts|
          groups = self.order(order || "name ASC")

          opts ||= {}

          if !opts[:include_pseudogroups]
            groups = groups.where("groups.id > 0") unless opts[:include_everyone]
            groups =
              groups.where(
                "groups.id NOT IN (:ids)",
                ids: [Group::AUTO_GROUPS[:anonymous_users], Group::AUTO_GROUPS[:logged_in_users]],
              )
          else
            groups = groups.where("groups.id > 0") unless opts[:include_everyone]
          end

          if !user&.admin
            is_staff = !!user&.staff?

            if user.blank?
              sql = "groups.members_visibility_level = :public"
            elsif is_staff
              sql = <<~SQL
                groups.members_visibility_level IN (:public, :logged_on_users, :members, :staff)
                OR
                groups.id IN (
                  SELECT g.id
                    FROM groups g
                    JOIN group_users gu ON gu.group_id = g.id
                    AND gu.user_id = :user_id
                    AND gu.owner
                  WHERE g.members_visibility_level = :owners
                )
              SQL
            else
              sql = <<~SQL
          groups.id IN (
            SELECT id
              FROM groups
            WHERE members_visibility_level IN (:public, :logged_on_users)

            UNION ALL

            SELECT g.id
              FROM groups g
              JOIN group_users gu ON gu.group_id = g.id AND gu.user_id = :user_id
            WHERE g.members_visibility_level = :members

            UNION ALL

            SELECT g.id
              FROM groups g
              JOIN group_users gu ON gu.group_id = g.id AND gu.user_id = :user_id AND gu.owner
            WHERE g.members_visibility_level IN (:staff, :owners)
          )
        SQL
            end

            params = Group.visibility_levels.to_h.merge(user_id: user&.id, is_staff: is_staff)
            groups = groups.where(sql, params)
          end

          groups
        }

  scope :mentionable,
        lambda { |user, include_public: true|
          groups =
            where(
              mentionable_sql_clause(include_public: include_public),
              levels: alias_levels(user),
              user_id: user&.id,
            )
          DiscoursePluginRegistry.apply_modifier(
            :mentionable_groups,
            groups,
            { user: user, include_public: include_public },
          )
        }

  scope :messageable,
        lambda { |user|
          where(
            "groups.messageable_level in (:levels) OR
          (
            groups.messageable_level = #{ALIAS_LEVELS[:members_mods_and_admins]} AND groups.id in (
            SELECT group_id FROM group_users WHERE user_id = :user_id)
          ) OR (
            groups.messageable_level = #{ALIAS_LEVELS[:owners_mods_and_admins]} AND groups.id in (
            SELECT group_id FROM group_users WHERE user_id = :user_id AND owner IS TRUE)
          )",
            levels: alias_levels(user),
            user_id: user && user.id,
          )
        }

  def self.mentionable_sql_clause(include_public: true)
    clause = +<<~SQL
      groups.mentionable_level in (:levels)
      OR (
        groups.mentionable_level = #{ALIAS_LEVELS[:members_mods_and_admins]}
        AND groups.id in (
          SELECT group_id FROM group_users WHERE user_id = :user_id)
      ) OR (
        groups.mentionable_level = #{ALIAS_LEVELS[:owners_mods_and_admins]}
        AND groups.id in (
          SELECT group_id FROM group_users WHERE user_id = :user_id AND owner IS TRUE)
      )
      SQL

    clause << "OR visibility_level = #{Group.visibility_levels[:public]}" if include_public

    clause
  end

  def self.alias_levels(user)
    if user&.admin?
      [
        ALIAS_LEVELS[:everyone],
        ALIAS_LEVELS[:only_admins],
        ALIAS_LEVELS[:mods_and_admins],
        ALIAS_LEVELS[:members_mods_and_admins],
        ALIAS_LEVELS[:owners_mods_and_admins],
      ]
    elsif user&.moderator?
      [
        ALIAS_LEVELS[:everyone],
        ALIAS_LEVELS[:mods_and_admins],
        ALIAS_LEVELS[:members_mods_and_admins],
        ALIAS_LEVELS[:owners_mods_and_admins],
      ]
    else
      [ALIAS_LEVELS[:everyone]]
    end
  end

  def smtp_from_address
    email_from_alias.presence || email_username
  end

  def downcase_incoming_email
    self.incoming_email = (incoming_email || "").strip.downcase.presence
  end

  def cook_bio
    if bio_raw.present?
      self.bio_cooked = PrettyText.cook(bio_raw)
    else
      self.bio_cooked = nil
    end
  end

  def bio_summary
    PrettyText.excerpt(
      bio_cooked,
      300,
      strip_links: true,
      strip_images: true,
      text_entities: true,
      plain_hashtags: true,
    ).presence
  end

  def record_email_setting_changes!(user)
    if (previous_changes.keys & SMTP_SETTING_ATTRIBUTES).any?
      self.smtp_updated_at = Time.zone.now
      self.smtp_updated_by_id = user.id
    end

    self.smtp_enabled = [smtp_port, smtp_server, email_password, email_username].all?(&:present?)

    save
  end

  def incoming_email_validator
    return if incoming_email.blank?

    incoming_email
      .split("|")
      .each do |email|
        escaped = Rack::Utils.escape_html(email)
        if !Email.is_valid?(email)
          errors.add(:base, I18n.t("groups.errors.invalid_incoming_email", email: escaped))
        elsif group = Group.where.not(id: id).find_by_email(email)
          errors.add(
            :base,
            I18n.t(
              "groups.errors.email_already_used_in_group",
              email: escaped,
              group_name: Rack::Utils.escape_html(group.name),
            ),
          )
        elsif category = Category.find_by_email(email)
          errors.add(
            :base,
            I18n.t(
              "groups.errors.email_already_used_in_category",
              email: escaped,
              category_name: Rack::Utils.escape_html(category.name),
            ),
          )
        end
      end
  end

  def posts_for(guardian, opts = nil)
    result =
      Post
        .joins(:topic, user: :groups, topic: :category)
        .preload(:topic, user: :groups, topic: :category)
        .references(:posts, :topics, :category)
        .where(groups: { id: id })
        .where.not(topics: { archetype: Archetype.private_message })
        .where("topics.visible")
        .where(post_type: [Post.types[:regular], Post.types[:moderator_action]])

    filter_posts_for_guardian(result, guardian, opts)
  end

  def mentioned_posts_for(guardian, opts = nil)
    result =
      Post
        .joins(:group_mentions)
        .includes(:user, :topic, topic: :category)
        .references(:posts, :topics, :category)
        .where.not(topics: { archetype: Archetype.private_message })
        .where("topics.visible")
        .where(post_type: Post.types[:regular])
        .where("group_mentions.group_id = ?", id)

    filter_posts_for_guardian(result, guardian, opts)
  end

  def filter_posts_for_guardian(result, guardian, opts = nil)
    opts ||= {}

    if opts[:category_id].present?
      result = result.where("topics.category_id = ?", opts[:category_id].to_i)
    end

    result =
      result.where.not(
        topics: {
          id: SharedDraft.select(:topic_id),
        },
      ) if !guardian.can_see_shared_draft?

    result = guardian.filter_allowed_categories(result)
    result = guardian.filter_hidden_posts(result)
    if opts[:before_post_id]
      before_post_id = opts[:before_post_id].to_i
      before_post_created_at = result.where(posts: { id: before_post_id }).pick("posts.created_at")
      result =
        if before_post_created_at
          result.where(
            "(posts.created_at, posts.id) < (:created_at, :id)",
            created_at: before_post_created_at,
            id: before_post_id,
          )
        else
          result.none
        end
    end
    result = result.where("posts.created_at < ?", opts[:before].to_datetime) if opts[:before]
    result.order("posts.created_at DESC, posts.id DESC")
  end

  def self.trust_group_ids
    Group.auto_groups_between(:trust_level_0, :trust_level_4).to_a
  end

  class GroupPmUserLimitExceededError < StandardError
  end

  def set_message_default_notification_levels!(topic, ignore_existing: false)
    if user_count > SiteSetting.group_pm_user_limit
      raise GroupPmUserLimitExceededError,
            I18n.t(
              "groups.errors.default_notification_level_users_limit",
              count: SiteSetting.group_pm_user_limit,
              group_name: name,
            )
    end

    group_users
      .pluck(:user_id, :notification_level)
      .each do |user_id, notification_level|
        next if user_id == Discourse::SYSTEM_USER_ID
        next if user_id == topic.user_id
        next if ignore_existing && TopicUser.where(user_id: user_id, topic_id: topic.id).exists?

        action =
          case notification_level
          when TopicUser.notification_levels[:tracking]
            "track!"
          when TopicUser.notification_levels[:regular]
            "regular!"
          when TopicUser.notification_levels[:muted]
            "mute!"
          when TopicUser.notification_levels[:watching]
            "watch!"
          else
            "track!"
          end

        topic.notifier.public_send(action, user_id)
      end
  end

  def self.set_category_and_tag_default_notification_levels!(user, group_name)
    if group = lookup_group(group_name)
      GroupUser.set_category_notifications(group, user)
      GroupUser.set_tag_notifications(group, user)
    end
  end

  def self.can_use_name?(name, group)
    UsernameValidator.new(
      name,
      skip_length_validation: group.automatic,
      skip_watched_words: true,
    ).valid_format? && (group.name == name || !User.username_exists?(name))
  end

  def self.refresh_automatic_group!(name)
    return unless id = AUTO_GROUPS[name]

    unless group = lookup_group(name)
      group = Group.new(name: name.to_s, automatic: true)

      if AUTO_GROUPS[:moderators] == id
        group.default_notification_level = 2
        group.messageable_level = ALIAS_LEVELS[:everyone]
      end

      group.id = id
      group.save!
    end

    # don't allow shoddy localization to break this
    localized_name = I18n.t("groups.default_names.#{name}", locale: SiteSetting.default_locale)
    default_name = I18n.t("groups.default_names.#{name}")

    if can_use_name?(localized_name, group)
      group.name = localized_name
    elsif can_use_name?(default_name, group)
      group.name = default_name
    end

    group.full_name =
      I18n.t("groups.default_full_names.#{name}", locale: SiteSetting.default_locale)

    # the everyone, anonymous_users, and logged_in_users groups are special - they
    # represent implicit populations (unauthenticated visitors, or all logged-in
    # users) that cannot be enumerated via group_users rows.
    case name
    when :everyone, :anonymous_users, :logged_in_users
      group.visibility_level = Group.visibility_levels[:logged_on_users]
      group.save!
      return group
    when :moderators
      group.update!(messageable_level: ALIAS_LEVELS[:everyone])
    end

    if group.visibility_level == Group.visibility_levels[:public]
      group.update!(visibility_level: Group.visibility_levels[:logged_on_users])
    end

    remove_users_from_automatic_group(group:, name:)

    # Add people to groups
    insert_subquery =
      case name
      when :admins
        "SELECT id FROM users WHERE admin AND NOT staged"
      when :moderators
        "SELECT id FROM users WHERE moderator AND NOT staged"
      when :staff
        "SELECT id FROM users WHERE (moderator OR admin) AND NOT staged"
      when :trust_level_1, :trust_level_2, :trust_level_3, :trust_level_4
        "SELECT id FROM users WHERE trust_level >= #{id - 10} AND NOT staged"
      when :trust_level_0
        "SELECT id FROM users WHERE NOT staged"
      end

    added_user_ids = DB.query_single <<-SQL
      INSERT INTO group_users (group_id, user_id, created_at, updated_at)
           SELECT #{group.id}, X.id, now(), now()
             FROM group_users
       RIGHT JOIN (#{insert_subquery}) X ON X.id = user_id AND group_id = #{group.id}
            WHERE user_id IS NULL
       RETURNING group_users.user_id
    SQL

    group.save!

    if added_user_ids.present?
      Jobs.enqueue(
        :publish_group_membership_updates,
        user_ids: added_user_ids,
        group_id: group.id,
        type: AUTO_GROUPS_ADD,
      )
    end

    # we want to ensure consistency
    Group.reset_user_count(group)

    group
  end

  def self.ensure_consistency!
    reset_all_counters!
    refresh_automatic_groups!
    refresh_has_messages!
  end

  def self.reset_user_count(group)
    reset_groups_user_count!(only_group_ids: [group.id])
  end

  def self.reset_all_counters!
    reset_groups_user_count!
  end

  def self.reset_groups_user_count!(only_group_ids: [])
    params = { auto_group_ids: AUTO_GROUP_IDS.keys }
    params[:only_group_ids] = only_group_ids.map(&:to_i) if only_group_ids.present?

    DB.exec(<<~SQL, params)
      WITH tally AS (
        SELECT
          g.id AS group_id,
          COUNT(gu.user_id) AS users
        FROM groups g
        LEFT JOIN group_users gu
          ON gu.group_id = g.id
         AND (gu.user_id > 0 OR (g.automatic AND g.id NOT IN (:auto_group_ids)))
        #{"WHERE g.id IN (:only_group_ids)" if params[:only_group_ids]}
        GROUP BY g.id
      )
      UPDATE groups
         SET user_count = tally.users
        FROM tally
       WHERE id = tally.group_id
         AND user_count <> tally.users
    SQL
  end
  private_class_method :reset_groups_user_count!

  def self.remove_users_from_automatic_group(group:, name:)
    remove_subquery =
      case name
      when :admins
        "SELECT id FROM users WHERE NOT admin OR staged"
      when :moderators
        "SELECT id FROM users WHERE NOT moderator OR staged"
      when :staff
        "SELECT id FROM users WHERE (NOT admin AND NOT moderator) OR staged"
      when :trust_level_0, :trust_level_1, :trust_level_2, :trust_level_3, :trust_level_4
        "SELECT id FROM users WHERE trust_level < #{group.id - 10} OR staged"
      end

    removed_user_ids = DB.query_single(<<~SQL)
        DELETE FROM group_users
        USING (#{remove_subquery}) X
        WHERE group_id = #{group.id}
          AND user_id = X.id
        RETURNING group_users.user_id
      SQL

    return if removed_user_ids.blank?

    DB.exec(<<~SQL, group_id: group.id, user_ids: removed_user_ids)
      UPDATE users
      SET flair_group_id = NULL
      WHERE id IN (:user_ids) AND flair_group_id = :group_id
    SQL

    DB.exec(<<~SQL, group_id: group.id, user_ids: removed_user_ids)
      UPDATE users
      SET primary_group_id = NULL
      WHERE id IN (:user_ids) AND primary_group_id = :group_id
    SQL

    DB.exec(<<~SQL, user_ids: removed_user_ids, title: group.title) if group.title.present?
        UPDATE users
        SET title = NULL
        WHERE id IN (:user_ids) AND title = :title
      SQL

    Jobs.enqueue(
      :publish_group_membership_updates,
      user_ids: removed_user_ids,
      group_id: group.id,
      type: AUTO_GROUPS_REMOVE,
    )
  end
  private_class_method :remove_users_from_automatic_group

  def self.refresh_automatic_groups!(*args)
    args = AUTO_GROUPS.keys if args.empty?
    args.each { |group| refresh_automatic_group!(group) }
  end

  def self.refresh_has_messages!
    DB.exec <<-SQL
      UPDATE groups g SET has_messages = false
      WHERE NOT EXISTS (SELECT tg.id
                          FROM topic_allowed_groups tg
                    INNER JOIN topics t ON t.id = tg.topic_id
                         WHERE tg.group_id = g.id
                           AND t.deleted_at IS NULL)
      AND g.has_messages = true
    SQL
  end

  def self.ensure_automatic_groups!
    AUTO_GROUPS.each_key { |name| refresh_automatic_group!(name) unless lookup_group(name) }
  end

  def self.[](name)
    lookup_group(name) || refresh_automatic_group!(name)
  end

  def self.search_groups(name, groups: nil, custom_scope: {}, sort: :none)
    groups ||= Group

    relation =
      groups.where(
        "groups.name ILIKE :term_like OR groups.full_name ILIKE :term_like",
        term_like: "%#{name}%",
      )

    if sort == :auto
      prefix = "#{name.gsub("_", "\\_")}%"
      relation =
        relation.reorder(
          DB.sql_fragment(
            "CASE WHEN groups.name ILIKE :like OR groups.full_name ILIKE :like THEN 0 ELSE 1 END ASC, groups.name ASC",
            like: prefix,
          ),
        )
    end

    relation
  end

  def self.find_by_id_or_name(value)
    value = value.to_s.strip
    return if value.blank?
    return find_by(id: value) if value.match?(/\A\d+\z/)

    find_by("lower(name) = ?", value.downcase)
  end

  def self.lookup_group(name)
    if id = AUTO_GROUPS[name]
      Group.find_by(id: id)
    else
      unless group = Group.find_by(name: name)
        raise ArgumentError, "unknown group"
      end
      group
    end
  end

  def self.lookup_groups(group_ids: [], group_names: [])
    if group_ids.present?
      group_ids = group_ids.to_s.split(",") if !group_ids.is_a?(Array)
      group_ids.map!(&:to_i)
      groups = Group.where(id: group_ids) if group_ids.present?
    end

    if group_names.present?
      group_names = group_names.split(",")
      groups = (groups || Group).where(name: group_names) if group_names.present?
    end

    groups || []
  end

  def self.desired_trust_level_groups(trust_level)
    trust_group_ids.keep_if { |id| id == AUTO_GROUPS[:trust_level_0] || (trust_level + 10) >= id }
  end

  def self.refresh_automatic_groups_for_user!(user, new_user: false)
    automatic_group_ids = auto_groups_between(:admins, :trust_level_4)

    desired_group_ids = desired_trust_level_groups(user.trust_level)
    desired_group_ids << AUTO_GROUPS[:admins] if user.admin?
    desired_group_ids << AUTO_GROUPS[:moderators] if user.moderator?
    desired_group_ids << AUTO_GROUPS[:staff] if user.staff?

    if new_user
      to_remove = []
      to_add = desired_group_ids
    else
      current_group_ids =
        GroupUser.where(user_id: user.id, group_id: automatic_group_ids).pluck(:group_id)
      to_remove = current_group_ids - desired_group_ids
      to_add = desired_group_ids - current_group_ids
    end

    if to_remove.present? || to_add.present?
      groups_by_id = load_automatic_groups(to_remove + to_add)
      mutated_user_columns =
        to_remove.include?(user.primary_group_id) || to_remove.include?(user.flair_group_id) ||
          groups_by_id.values.any? { |group| mutates_user_columns?(group) }

      Group.transaction do
        if to_remove.present?
          removed_group_users =
            GroupUser.where(user_id: user.id, group_id: to_remove).order(:id).lock.to_a
          removed_group_users.each(&:destroy!)
          removed_group_users.each do |group_user|
            groups_by_id[group_user.group_id].trigger_user_removed_event(user)
          end
        end

        if to_add.present?
          add_automatic_groups_for_user!(user_or_id: user, group_ids: to_add, groups_by_id:)
        end
      end

      if mutated_user_columns
        if DB.transaction_open?
          DB.after_commit do
            next if user.destroyed?
            user.reload
          rescue ActiveRecord::RecordNotFound
            next
          end
        else
          user.reload
        end
      end
    end

    user.clear_group_caches
    user
  end

  def self.user_trust_level_change!(user_id, trust_level, new_user: false)
    user = user_id.is_a?(User) ? user_id : nil
    user_id = user.id if user

    desired = desired_trust_level_groups(trust_level)

    if !new_user
      undesired = trust_group_ids - desired
      GroupUser.where(group_id: undesired, user_id: user_id).delete_all if undesired.present?
    end

    added_group_ids =
      add_automatic_groups_for_user!(user_or_id: user || user_id, group_ids: desired)
    user.clear_group_caches if user
    added_group_ids
  end

  def self.mutates_user_columns?(group)
    group.title.present? || group.primary_group? ||
      (group.grant_trust_level.present? && !group.grant_trust_level.zero?)
  end
  private_class_method :mutates_user_columns?

  def self.load_automatic_groups(group_ids)
    return {} if group_ids.empty?

    groups_by_id = Group.where(id: group_ids).index_by(&:id)
    missing_ids = group_ids - groups_by_id.keys

    missing_ids.each do |group_id|
      name = AUTO_GROUP_IDS[group_id]
      groups_by_id[group_id] = refresh_automatic_group!(name) if name
    end

    groups_by_id
  end
  private_class_method :load_automatic_groups

  def self.add_automatic_groups_for_user!(user_or_id:, group_ids:, groups_by_id: nil)
    return [] if group_ids.empty?

    user = user_or_id.is_a?(User) ? user_or_id : nil
    user_id = user ? user.id : user_or_id
    groups_by_id ||= load_automatic_groups(group_ids)

    ordered_groups = group_ids.filter_map { |group_id| groups_by_id[group_id] }
    return [] if ordered_groups.empty?

    notification_levels = ordered_groups.map { |group| group.default_notification_level || 3 }

    added_group_ids =
      DB.query_single(<<~SQL, user_id:, group_ids: ordered_groups.map(&:id), notification_levels:)
          INSERT INTO group_users (group_id, user_id, notification_level, created_at, updated_at)
          SELECT t.group_id, :user_id, t.notification_level, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
          FROM UNNEST(ARRAY[:group_ids]::int[], ARRAY[:notification_levels]::int[]) AS t(group_id, notification_level)
          WHERE NOT EXISTS (
            SELECT 1
            FROM group_users gu
            WHERE gu.group_id = t.group_id AND gu.user_id = :user_id
          )
          ON CONFLICT (group_id, user_id) DO NOTHING
          RETURNING group_id
        SQL

    return [] if added_group_ids.empty?

    ActiveRecord::Base.connection.clear_query_cache

    added_group_id_set = added_group_ids.to_set
    added_groups = ordered_groups.select { |group| added_group_id_set.include?(group.id) }

    DB.after_commit { sync_automatic_group_add_side_effects(added_groups:, user_id:, user:) }

    event_user = user || User.find_by(id: user_id)
    added_groups.each { |group| group.trigger_user_added_event(event_user, true) } if event_user

    added_group_ids
  end
  private_class_method :add_automatic_groups_for_user!

  def self.sync_automatic_group_add_side_effects(added_groups:, user_id:, user: nil)
    counted_group_ids =
      added_groups.filter_map { |group| group.id if !group.hides_bot_members? || user_id > 0 }
    if counted_group_ids.present?
      DB.exec(<<~SQL, ids: counted_group_ids)
        UPDATE groups
        SET user_count = user_count + 1
        FROM (
          SELECT id
          FROM groups
          WHERE id IN (:ids)
          ORDER BY id
          FOR NO KEY UPDATE
        ) locked
        WHERE groups.id = locked.id
      SQL
      ActiveRecord::Base.connection.clear_query_cache
    end

    return if user&.destroyed?

    user_ids = [user_id]
    added_group_ids = added_groups.map(&:id)

    added_groups.each do |group|
      if mutates_user_columns?(group)
        GroupManager.new(group).sync_user_attribute_side_effects(user_ids)
      end
    end

    GroupUser.bulk_set_category_notifications_for_groups(group_ids: added_group_ids, user_ids:)
    GroupUser.bulk_set_tag_notifications_for_groups(group_ids: added_group_ids, user_ids:)
  end
  private_class_method :sync_automatic_group_add_side_effects

  # given something that might be a group name, id, or record, return the group id
  def self.group_id_from_param(group_param)
    return group_param.id if group_param.is_a?(Group)
    return group_param if group_param.is_a?(Integer)
    return Group[group_param].id if group_param.is_a?(Symbol)
    return group_param.to_i if group_param.to_i.to_s == group_param

    # subtle, using Group[] ensures the group exists in the DB
    Group[group_param.to_sym].id
  end

  def self.builtin
    Enum.new(:moderators, :admins, :trust_level_1, :trust_level_2)
  end

  def usernames=(val)
    current = usernames.split(",")
    expected = val.split(",")

    additions = expected - current
    deletions = current - expected

    map =
      Hash[
        *User
          .where(username: additions + deletions)
          .select("id,username")
          .map { |u| [u.username, u.id] }
          .flatten
      ]

    deletions = Set.new(deletions.map { |d| map[d] })

    @deletions = []
    group_users.each { |gu| @deletions << gu if deletions.include?(gu.user_id) }

    additions.each { |a| group_users.build(user_id: map[a]) }
  end

  def usernames
    users.pluck(:username).join(",")
  end

  PUBLISH_CATEGORIES_LIMIT = 10

  def add(user, notify: false, automatic: false)
    return false if user.nil?
    added_ids = GroupManager.new(self).add([user.id], automatic:)
    send_membership_notification(user) if notify && !added_ids.empty?

    self
  end

  def remove(user)
    return false if user.nil?
    GroupManager.new(self).remove([user.id]).present?
  end

  def trigger_user_added_event(user, automatic)
    DiscourseEvent.trigger(:user_added_to_group, user, self, automatic: automatic)
  end

  def trigger_user_removed_event(user)
    DiscourseEvent.trigger(:user_removed_from_group, user, self)
  end

  def add_owner(user)
    if group_user = group_users.find_by(user: user)
      group_user.update!(owner: true) if !group_user.owner
    else
      group_users.create!(user: user, owner: true)
    end
  end

  def self.find_by_email(email)
    where(
      "email_username = :email OR
        string_to_array(incoming_email, '|') @> ARRAY[:email] OR
        email_from_alias = :email",
      email: Email.downcase(email),
    ).first
  end

  def bulk_add(user_ids, automatic: false)
    GroupManager.new(self).add(user_ids, automatic:)
  end

  def bulk_remove(user_ids)
    GroupManager.new(self).remove(user_ids)
  end

  # Bots in built-in and hand-managed groups are incidental (e.g. the system user
  # as owner), but automatic groups maintained elsewhere may exist to hold bots.
  def hides_bot_members?
    !automatic || AUTO_GROUP_IDS.key?(id)
  end

  def listed_users(guardian)
    scope = hides_bot_members? ? human_users : users
    return scope if guardian.is_staff? || guardian.can_edit_group?(self)
    scope.where(active: true)
  end

  def recalculate_user_count
    Group.reset_user_count(self)
  end

  def add_automatically(user, subject: nil)
    if users.exclude?(user) && add(user)
      logger = GroupActionLogger.new(Discourse.system_user, self)
      logger.log_add_user_to_group(user, subject)
    end
  end

  def remove_automatically(user, subject: nil)
    if users.include?(user) && remove(user)
      logger = GroupActionLogger.new(Discourse.system_user, self)
      logger.log_remove_user_from_group(user, subject)
    end
  end

  def staff?
    STAFF_GROUPS.any? { |group| AUTO_GROUPS[group] == id }
  end

  def self.member_of(groups, user)
    groups.joins("LEFT JOIN group_users gu ON gu.group_id = groups.id ").where(
      "gu.user_id = ?",
      user.id,
    )
  end

  def self.owner_of(groups, user)
    member_of(groups, user).where("gu.owner")
  end

  def cache_group_users_for_destroyed_event
    @cached_group_user_ids = group_users.pluck(:user_id)
  end

  %i[group_created group_updated].each do |event|
    define_method("trigger_#{event}_event") do
      DiscourseEvent.trigger(event, self)
      true
    end
  end

  def trigger_group_destroyed_event
    DiscourseEvent.trigger(:group_destroyed, self, @cached_group_user_ids)
    true
  end

  def flair_type
    if flair_icon.present? && FLAIR_ICON_REGEX.match?(flair_icon.strip)
      :icon
    elsif flair_upload.present?
      :image
    end
  end

  def flair_url
    if flair_type == :icon
      flair_icon.strip
    elsif flair_type == :image
      upload_cdn_path(flair_upload.url)
    end
  end

  %i[muted regular tracking watching watching_first_post].each do |level|
    define_method("#{level}_category_ids=") do |category_ids|
      @category_notifications ||= {}
      @category_notifications[level] = category_ids
    end

    define_method("#{level}_tags=") do |tag_names|
      @tag_notifications ||= {}
      @tag_notifications[level] = tag_names
    end
  end

  attr_writer :notification_default_tags

  def set_default_notifications
    if @category_notifications
      @category_notifications.each do |level, category_ids|
        GroupCategoryNotificationDefault.batch_set(self, level, category_ids)
      end
    end

    if @tag_notifications
      @tag_notifications.each do |level, tag_names|
        GroupTagNotificationDefault.batch_set(
          self,
          level,
          tag_names,
          tags: @notification_default_tags || Tag.all,
        )
      end
      @tag_notifications = nil
    end
  end

  def email_username_domain
    email_username.split("@").last
  end

  def email_username_user
    email_username.split("@").first
  end

  def email_username_regex
    user = email_username_user
    domain = email_username_domain
    if user.present? && domain.present?
      /\A#{Regexp.escape(user)}(\+[^@]*)?@#{Regexp.escape(domain)}\z/i
    end
  end

  def notify_added_to_group(user, owner: false)
    SystemMessage.create_from_system_user(
      user,
      owner ? :user_added_to_group_as_owner : :user_added_to_group_as_member,
      group_name: name_full_preferred,
      group_path: "/g/#{name}",
      escape_markdown_params: %i[group_name],
    )
  end

  def name_full_preferred
    full_name.presence || name
  end

  def message_count
    return 0 unless has_messages
    TopicAllowedGroup.where(group_id: id).joins(:topic).count
  end

  def full_url
    "#{Discourse.base_url}/g/#{UrlHelper.encode_component(name)}"
  end

  protected

  def name_format_validator
    return if !name_changed?

    # avoid strip! here, it works now
    # but may not continue to work long term, especially
    # once we start returning frozen strings
    if name != (stripped = name.unicode_normalize.strip)
      self.name = stripped
    end

    UsernameValidator.perform_validation(
      self,
      "name",
      skip_length_validation: automatic,
      skip_watched_words: true,
    ) ||
      begin
        normalized_name = User.normalize_username(name)

        if will_save_change_to_name? && User.normalize_username(name_was) != normalized_name &&
             User.username_exists?(name)
          errors.add(:name, I18n.t("activerecord.errors.messages.taken"))
        end
      end
  end

  def name_cannot_be_reserved
    if RESERVED_NAMES.include?(name.to_s.downcase)
      errors.add(:name, I18n.t("activerecord.errors.messages.reserved", name: name))
    end
  end

  def automatic_membership_email_domains_validator
    return if automatic_membership_email_domains.blank?

    domains =
      Group.get_valid_email_domains(automatic_membership_email_domains) do |domain|
        errors.add :base, I18n.t("groups.errors.invalid_domain", domain: domain)
      end

    max_domains = SiteSetting.max_automatic_membership_email_domains

    if domains.size > max_domains
      errors.add :base, I18n.t("groups.errors.too_many_domains", max: max_domains)
    end

    domains.each do |domain|
      if domain.length > MAX_EMAIL_DOMAIN_LENGTH
        errors.add :base, I18n.t("groups.errors.invalid_domain", domain: domain)
      end
    end

    self.automatic_membership_email_domains = domains.join("|")
  end

  # hack around AR
  def destroy_deletions
    if @deletions
      @deletions.each do |gu|
        gu.destroy
        User.where(
          "id = ? AND primary_group_id = ?",
          gu.user_id,
          gu.group_id,
        ).update_all "primary_group_id = NULL"
      end
    end
    @deletions = nil
  end

  def automatic_group_membership
    if automatic_membership_email_domains.present?
      Jobs.enqueue(:automatic_group_membership, group_id: id)
    end
  end

  def update_title
    return if new_record? && !title.present?

    if saved_change_to_title?
      sql = <<~SQL
        UPDATE users
           SET title = :title
         WHERE (title = :title_was OR title = '' OR title IS NULL)
           AND COALESCE(title,'') <> COALESCE(:title,'')
           AND id IN (SELECT user_id FROM group_users WHERE group_id = :id)
      SQL

      DB.exec(sql, title: title, title_was: title_before_last_save, id: id)
    end
  end

  def update_primary_group
    return if new_record? && !primary_group?

    if saved_change_to_primary_group?
      sql = <<~SQL
        UPDATE users
        /*set*/
        /*where*/
      SQL

      %i[primary_group_id flair_group_id].each do |column|
        builder = DB.build(sql)
        builder.where(<<~SQL, id: id)
          id IN (
            SELECT user_id
            FROM group_users
            WHERE group_id = :id
          )
        SQL

        if primary_group
          builder.set("#{column} = :id")
          builder.where("#{column} IS NULL") if column == :flair_group_id
        else
          builder.set("#{column} = NULL")
          builder.where("#{column} = :id")
        end

        builder.exec
      end
    end
  end

  def self.automatic_membership_users(domains, group_id = nil)
    pattern = "@(#{domains.gsub(".", '\.')})$"

    users =
      User
        .joins(:user_emails)
        .where("user_emails.email ~* ?", pattern)
        .activated
        .where(staged: false)
    users =
      users.where(
        "users.id NOT IN (SELECT user_id FROM group_users WHERE group_users.group_id = ?)",
        group_id,
      ) if group_id.present?

    users
  end

  def self.get_valid_email_domains(value)
    valid_domains = []

    value
      .split("|")
      .each do |domain|
        domain =
          domain
            .strip
            .downcase
            .sub(%r{\Ahttps?://}, "")
            .sub(%r{/.*\z}, "")
            .sub(/\A.*@/, "")
            .sub(/:\d+\z/, "")

        next if domain.blank?

        if domain =~ Group::VALID_DOMAIN_REGEX
          valid_domains << domain
        else
          yield domain if block_given?
        end
      end

    valid_domains.uniq
  end

  private

  def send_membership_notification(user)
    Notification.create!(
      notification_type: Notification.types[:membership_request_accepted],
      user_id: user.id,
      data: { group_id: id, group_name: name }.to_json,
    )
  end

  def validate_grant_trust_level
    unless TrustLevel.valid?(grant_trust_level)
      errors.add(
        :base,
        I18n.t("groups.errors.grant_trust_level_not_valid", trust_level: grant_trust_level),
      )
    end
  end

  def can_allow_membership_requests
    valid = true

    valid =
      if persisted?
        group_users.where(owner: true).exists?
      else
        group_users.any?(&:owner)
      end

    errors.add(:base, I18n.t("groups.errors.cant_allow_membership_requests")) if !valid
  end

  def enqueue_update_mentions_job
    Jobs.enqueue(:update_group_mentions, previous_name: name_before_last_save, group_id: id)
  end
end

# == Schema Information
#
# Table name: groups
#
#  id                                 :integer          not null, primary key
#  allow_membership_requests          :boolean          default(FALSE), not null
#  allow_unknown_sender_topic_replies :boolean          default(FALSE), not null
#  assignable_level                   :integer          default(0), not null
#  automatic                          :boolean          default(FALSE), not null
#  automatic_membership_email_domains :text
#  bio_cooked                         :text
#  bio_raw                            :text
#  default_notification_level         :integer          default(3), not null
#  email_from_alias                   :string
#  email_password                     :string
#  email_username                     :string
#  flair_bg_color                     :string
#  flair_color                        :string
#  flair_icon                         :string
#  full_name                          :string
#  grant_trust_level                  :integer
#  has_messages                       :boolean          default(FALSE), not null
#  incoming_email                     :string
#  members_visibility_level           :integer          default(0), not null
#  membership_request_template        :text
#  mentionable_level                  :integer          default(0)
#  messageable_level                  :integer          default(0)
#  name                               :string           not null
#  primary_group                      :boolean          default(FALSE), not null
#  public_admission                   :boolean          default(FALSE), not null
#  public_exit                        :boolean          default(FALSE), not null
#  publish_read_state                 :boolean          default(FALSE), not null
#  smtp_enabled                       :boolean          default(FALSE)
#  smtp_port                          :integer
#  smtp_server                        :string
#  smtp_ssl_mode                      :integer          default(0), not null
#  smtp_updated_at                    :datetime
#  title                              :string
#  user_count                         :integer          default(0), not null
#  visibility_level                   :integer          default(0), not null
#  created_at                         :datetime         not null
#  updated_at                         :datetime         not null
#  flair_upload_id                    :integer
#  smtp_updated_by_id                 :integer
#
# Indexes
#
#  index_groups_on_incoming_email  (incoming_email) UNIQUE
#  index_groups_on_name            (name) UNIQUE
#
