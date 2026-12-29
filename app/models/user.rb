# frozen_string_literal: true

class User < ActiveRecord::Base
  include Searchable
  include Roleable
  include HasCustomFields
  include SecondFactorManager
  include HasDestroyedWebHook
  include HasDeprecatedColumns

  DEFAULT_FEATURED_BADGE_COUNT = 3
  MAX_SIMILAR_USERS = 10
  MAX_FILTER_TERMS = 50
  ONE_TIME_PASSWORD_LIFETIME = 10.minutes
  STAFF_REASON_SANITIZER = Rails::Html::SafeListSanitizer.new
  STAFF_REASON_ALLOWED_TAGS = %w[a br].freeze
  STAFF_REASON_ALLOWED_ATTRIBUTES = %w[href rel target].freeze

  deprecate_column :flag_level, drop_from: "3.2"

  # not deleted on user delete
  has_many :posts
  has_many :topics
  has_many :uploads

  has_many :category_users, dependent: :destroy
  has_many :tag_users, dependent: :destroy
  has_many :user_api_keys, dependent: :destroy
  has_many :mcp_oauth_authorizations, dependent: :destroy
  has_many :mcp_oauth_access_tokens, dependent: :destroy
  has_many :topic_allowed_users, dependent: :destroy
  has_many :user_archived_messages, dependent: :destroy
  has_many :email_change_requests, dependent: :destroy
  has_many :email_tokens, dependent: :destroy
  has_many :topic_links, dependent: :destroy
  has_many :user_uploads, dependent: :destroy
  has_many :upload_references, as: :target, dependent: :destroy
  has_many :user_emails, dependent: :destroy, autosave: true
  has_many :user_associated_accounts, dependent: :destroy
  has_many :oauth2_user_infos, dependent: :destroy
  has_many :user_second_factors, dependent: :destroy
  has_many :user_badges, -> { for_enabled_badges }, dependent: :destroy
  has_many :user_auth_tokens, dependent: :destroy
  has_many :group_users, dependent: :destroy
  has_many :user_warnings, dependent: :destroy
  has_many :api_keys, dependent: :destroy
  has_many :push_subscriptions, dependent: :destroy
  has_many :acting_group_histories,
           dependent: :destroy,
           foreign_key: :acting_user_id,
           class_name: "GroupHistory"
  has_many :targeted_group_histories,
           dependent: :destroy,
           foreign_key: :target_user_id,
           class_name: "GroupHistory"
  has_many :reviewable_scores, dependent: :destroy
  has_many :invites, foreign_key: :invited_by_id, dependent: :destroy
  has_many :user_custom_fields, dependent: :destroy
  has_many :user_associated_groups, dependent: :destroy
  has_many :pending_posts,
           -> { merge(Reviewable.pending) },
           class_name: "ReviewableQueuedPost",
           foreign_key: :target_created_by_id

  has_one :user_option, dependent: :destroy
  has_one :user_avatar, dependent: :destroy
  has_one :primary_email,
          -> { where(primary: true) },
          class_name: "UserEmail",
          dependent: :destroy,
          autosave: true,
          validate: false
  has_one :user_stat, dependent: :destroy
  has_one :user_profile, dependent: :destroy, inverse_of: :user
  has_one :single_sign_on_record, dependent: :destroy
  has_one :anonymous_user_master,
          class_name: "AnonymousUser",
          dependent: :destroy,
          strict_loading: false
  # Retain the shadow marker after master deletion to prevent independent login.
  has_one :anonymous_user_shadow,
          ->(record) { where(active: true) },
          foreign_key: :master_user_id,
          class_name: "AnonymousUser"
  has_many :anonymous_user_shadows, foreign_key: :master_user_id, class_name: "AnonymousUser"
  has_one :invited_user, dependent: :destroy
  has_one :user_notification_schedule, dependent: :destroy
  has_one :user_password, class_name: "UserPassword", dependent: :destroy, autosave: true

  # delete all is faster but bypasses callbacks
  has_many :bookmarks, dependent: :delete_all
  has_many :notifications, dependent: :delete_all
  has_many :topic_users, dependent: :delete_all
  has_many :incoming_emails, dependent: :delete_all
  has_many :user_visits, dependent: :delete_all
  has_many :user_auth_token_logs, dependent: :delete_all
  has_many :group_requests, dependent: :delete_all
  has_many :muted_user_records, class_name: "MutedUser", dependent: :delete_all
  has_many :ignored_user_records, class_name: "IgnoredUser", dependent: :delete_all
  has_many :do_not_disturb_timings, dependent: :delete_all
  has_many :reviewable_histories, foreign_key: :created_by_id, dependent: :delete_all
  has_many :sidebar_sections, dependent: :destroy
  has_many :user_histories, foreign_key: :target_user_id
  has_one :user_status, dependent: :destroy

  # dependent deleting handled via before_destroy (special cases)
  has_many :user_actions
  has_many :post_actions
  has_many :post_timings
  has_many :directory_items
  has_many :email_logs
  has_many :security_keys, -> { where(enabled: true) }, class_name: "UserSecurityKey"
  has_many :all_security_keys, class_name: "UserSecurityKey"

  has_many :badges, through: :user_badges
  has_many :default_featured_user_badges,
           -> do
             max_featured_rank =
               (
                 if SiteSetting.max_favorite_badges > 0
                   SiteSetting.max_favorite_badges + 1
                 else
                   DEFAULT_FEATURED_BADGE_COUNT
                 end
               )
             for_enabled_badges.grouped_with_count.where("featured_rank <= ?", max_featured_rank)
           end,
           class_name: "UserBadge"

  has_many :topics_allowed, through: :topic_allowed_users, source: :topic
  has_many :groups, through: :group_users
  has_many :secure_categories, -> { distinct }, through: :groups, source: :categories
  has_many :associated_groups, through: :user_associated_groups, dependent: :destroy

  # deleted in user_second_factors relationship
  has_many :totps,
           -> { where(method: UserSecondFactor.methods[:totp], enabled: true) },
           class_name: "UserSecondFactor"

  has_one :master_user, through: :anonymous_user_master
  has_one :shadow_user, through: :anonymous_user_shadow, source: :user
  has_many :anonymous_shadow_users, through: :anonymous_user_shadows, source: :user

  has_one :profile_background_upload, through: :user_profile
  has_one :card_background_upload, through: :user_profile
  belongs_to :approved_by, class_name: "User"
  belongs_to :primary_group, class_name: "Group"
  belongs_to :flair_group, class_name: "Group"

  has_many :muted_users, through: :muted_user_records
  has_many :ignored_users, through: :ignored_user_records

  belongs_to :uploaded_avatar, class_name: "Upload"

  has_many :sidebar_section_links, dependent: :delete_all
  has_many :embeddable_hosts

  delegate :last_sent_email_address, to: :email_logs

  validates :username, presence: true
  validate :username_validator, if: :will_save_change_to_username?
  validate :password_validator
  validate :name_validator, if: :will_save_change_to_name?
  validates :name, user_full_name: true, if: :will_save_change_to_name?, length: { maximum: 255 }
  validates :ip_address, allowed_ip_address: { on: :create }
  validates :primary_email, presence: true, unless: :skip_email_validation
  validates :email,
            email: true,
            if: -> { will_save_change_to_staged?(from: true, to: false) && !skip_email_validation }
  validates :validatable_user_fields_values,
            watched_words: true,
            unless: :should_skip_user_fields_validation?

  validates_associated :primary_email,
                       message: ->(_, user_email) do
                         user_email[:value]&.errors&.[](:email)&.first.to_s
                       end

  after_initialize :add_trust_level

  before_validation :set_skip_validate_email

  before_save :update_usernames
  before_save :match_primary_group_changes
  before_save :check_if_title_is_badged_granted
  before_save :apply_watched_words, unless: :should_skip_user_fields_validation?
  around_save :with_password_change_revocation,
              if: -> { @raw_password && persisted? },
              prepend: true
  after_create :create_email_token
  after_create :create_user_stat
  after_create :create_user_option
  after_create :create_user_profile
  after_create :set_random_avatar
  after_create :ensure_in_trust_level_group
  after_create :set_default_categories_preferences
  after_create :set_default_tags_preferences
  after_create :set_default_sidebar_section_links
  before_update :discard_unverified_credentials, if: -> { will_save_change_to_active?(to: true) }
  after_update :set_default_sidebar_section_links, if: Proc.new { saved_change_to_staged? }

  after_update :trigger_user_updated_event,
               if: Proc.new { human? && saved_change_to_uploaded_avatar_id? }

  after_update :trigger_user_automatic_group_refresh, if: :saved_change_to_staged?
  after_update :change_display_name, if: :saved_change_to_name?

  before_destroy :revoke_credentials_before_destroy, prepend: true
  after_destroy :reassign_acl_ownership, unless: :new_record?
  after_destroy :clear_acls
  after_destroy :clear_username_site_settings

  def reassign_acl_ownership
    AccessControlList::ReassignDeletedUserOwnership.call!(
      guardian: Discourse.system_user.guardian,
      params: {
        user_id: id,
        username: username,
        deleted_at: Time.current,
      },
    )
  end

  def clear_acls
    Jobs.enqueue(:cleanup_acls_for_deleted, user_id: id)
  end

  after_save :clear_raw_password, if: -> { @raw_password }
  after_save :clear_global_notice_if_needed
  after_save :refresh_avatar
  after_save :badge_grant
  after_save :index_search
  after_save :rename_in_username_site_settings,
             if: -> { saved_change_to_username? && !previously_new_record? }
  after_save :check_site_contact_username

  after_save do
    if saved_change_to_uploaded_avatar_id?
      UploadReference.ensure_exist!(upload_ids: [uploaded_avatar_id], target: self)
    end
  end

  after_commit :trigger_user_created_event, on: :create
  after_commit :trigger_user_destroyed_event, on: :destroy
  after_commit :deactivate_anonymous_shadow_users!, on: :update, if: :deactivated?
  after_commit :suspend_anonymous_shadow_users!, on: :update, if: :newly_suspended?

  before_destroy do
    # These tables don't have primary keys, so destroying them with activerecord is tricky:
    PostTiming.where(user_id: id).delete_all
    TopicViewItem.where(user_id: id).delete_all
    UserAction.where(
      "user_id = :user_id OR target_user_id = :user_id OR acting_user_id = :user_id",
      user_id: id,
    ).delete_all

    # we need to bypass the default scope here, which appears not bypassed for :delete_all
    # however :destroy it is bypassed
    PostAction.with_deleted.where(user_id: id).delete_all

    # This is a perf optimisation to ensure we hit the index
    # without this we need to scan a much larger number of rows
    DirectoryItem
      .where(user_id: id)
      .where("period_type in (?)", DirectoryItem.period_types.values)
      .delete_all

    # our relationship filters on enabled, this makes sure everything is deleted
    UserSecurityKey.where(user_id: id).delete_all

    Developer.where(user_id: id).delete_all
    DraftSequence.where(user_id: id).delete_all
    GivenDailyLike.where(user_id: id).delete_all
    MutedUser.where(user_id: id).or(MutedUser.where(muted_user_id: id)).delete_all
    IgnoredUser.where(user_id: id).or(IgnoredUser.where(ignored_user_id: id)).delete_all
    UserAvatar.where(user_id: id).delete_all
  end

  # Skip validating email, for example from a particular auth provider plugin
  attr_accessor :skip_email_validation
  attr_accessor :keep_password_on_activation
  attr_accessor :verified_associated_account_id
  attr_accessor :enforce_username_restrictions

  # DiscourseConnect is authoritative for usernames, so watched words must not block SSO users.
  attr_accessor :skip_username_watched_words_validation

  # Whether we need to be sending a system message after creation
  attr_accessor :send_welcome_message

  # Set before saving a new password to also revoke the user's authorized apps
  attr_accessor :revoke_connected_apps_on_password_change

  # Counts of apps revoked by the last password change, when it revoked them
  attr_reader :revoked_connected_apps

  # This is just used to pass some information into the serializer
  attr_accessor :notification_channel_position

  # set to true to optimize creation and save for imports
  attr_accessor :import_mode

  # Cache for user custom fields. Currently it is used to display quick search results
  attr_accessor :custom_data

  # Information if user was authenticated with OAuth
  attr_accessor :authenticated_with_oauth

  # Attributes used when admin is impersonating a user
  attr_accessor :is_impersonating
  attr_accessor :impersonation_expires_at

  scope :with_email,
        ->(email) { joins(:user_emails).where("lower(user_emails.email) IN (?)", email) }

  scope :with_primary_email,
        ->(email) do
          joins(:user_emails).where(
            "lower(user_emails.email) IN (?) AND user_emails.primary",
            email,
          )
        end

  scope :bot_users, -> { where("users.id <= 0") }
  scope :interactive_bots,
        -> { bot_users.where(interactive_bot: true).where.not(id: Discourse::SYSTEM_USER_ID) }

  scope :human_users,
        ->(allowed_bot_user_ids: nil) do
          if allowed_bot_user_ids.present?
            where("users.id > 0 OR users.id IN (?)", allowed_bot_user_ids)
          else
            where("users.id > 0")
          end
        end

  # excluding fake users like the system user or anonymous users
  scope :real,
        ->(allowed_bot_user_ids: nil) do
          human_users(allowed_bot_user_ids: allowed_bot_user_ids).where(
            "NOT EXISTS(
                     SELECT 1
                     FROM anonymous_users a
                     WHERE a.user_id = users.id
                  )",
          )
        end

  # TODO-PERF: There is no indexes on any of these
  # and NotifyMailingListSubscribers does a select-all-and-loop
  # may want to create an index on (active, silence, suspended_till)?
  scope :silenced, -> { where("silenced_till IS NOT NULL AND silenced_till > ?", Time.zone.now) }
  scope :not_silenced, -> { where("silenced_till IS NULL OR silenced_till <= ?", Time.zone.now) }
  scope :suspended, -> { where("suspended_till IS NOT NULL AND suspended_till > ?", Time.zone.now) }
  scope :not_suspended, -> { where("suspended_till IS NULL OR suspended_till <= ?", Time.zone.now) }
  scope :activated, -> { where(active: true) }
  scope :not_activated, -> { where(active: false) }
  scope :not_staged, -> { where(staged: false) }
  scope :approved, -> { where(approved: true) }

  scope :filter_by_username,
        ->(filter) do
          if filter.is_a?(Array)
            terms = filter.map(&:to_s).reject(&:blank?)
            raise Discourse::InvalidParameters.new(:filter) if terms.size > MAX_FILTER_TERMS

            patterns = terms.map { |term| "%#{ActiveRecord::Base.sanitize_sql_like(term)}%" }

            patterns.empty? ? all : where("username_lower ILIKE ANY (ARRAY[:patterns])", patterns:)
          else
            where("username_lower ILIKE ?", "%#{filter}%")
          end
        end

  scope :filter_by_username_or_email,
        ->(filter) do
          if filter.is_a?(String) && filter =~ /.+@.+/
            # probably an email so try the bypass
            if user_id = UserEmail.where("lower(email) = ?", filter.downcase).pick(:user_id)
              return where("users.id = ?", user_id)
            end
          end

          users = joins(:primary_email)

          if filter.is_a?(Array)
            terms = filter.map(&:to_s).reject(&:blank?)
            raise Discourse::InvalidParameters.new(:filter) if terms.size > MAX_FILTER_TERMS
            return users if terms.empty?

            patterns = terms.map { |term| "%#{ActiveRecord::Base.sanitize_sql_like(term)}%" }

            users.where(
              "username_lower ILIKE ANY (ARRAY[:patterns]) OR lower(user_emails.email) IN (:emails)",
              patterns:,
              emails: terms.map(&:downcase),
            )
          else
            users.where(
              "username_lower ILIKE :filter OR lower(user_emails.email) ILIKE :filter",
              filter: "%#{filter}%",
            )
          end
        end

  scope :watching_topic,
        ->(topic) do
          joins(
            DB.sql_fragment(
              "LEFT JOIN category_users ON category_users.user_id = users.id AND category_users.category_id = :category_id",
              category_id: topic.category_id,
            ),
          )
            .joins(
              DB.sql_fragment(
                "LEFT JOIN topic_users ON topic_users.user_id = users.id AND topic_users.topic_id = :topic_id",
                topic_id: topic.id,
              ),
            )
            .joins(
              "LEFT JOIN tag_users ON tag_users.user_id = users.id AND tag_users.tag_id IN (#{topic.tag_ids.join(",").presence || "NULL"})",
            )
            .where(
              "category_users.notification_level > 0 OR topic_users.notification_level > 0 OR tag_users.notification_level > 0",
            )
        end

  module NewTopicDuration
    ALWAYS = -1
    LAST_VISIT = -2
  end

  MAX_STAFF_DELETE_POST_COUNT = 5

  def self.user_tips
    @user_tips ||=
      Enum.new(
        first_notification: 1,
        topic_timeline: 2,
        post_menu: 3,
        topic_notification_levels: 4,
        suggested_topics: 5,
      )
  end

  def should_skip_user_fields_validation?
    custom_fields_clean? || SiteSetting.disable_watched_word_checking_in_user_fields
  end

  def all_sidebar_sections
    sidebar_sections
      .or(SidebarSection.public_sections)
      .includes(:localizations, sidebar_urls: :localizations)
      .order("(section_type IS NOT NULL) DESC, (public IS TRUE) DESC")
  end

  def secured_sidebar_category_ids(user_guardian = nil)
    user_guardian ||= guardian

    SidebarSectionLink.where(user_id: id, linkable_type: "Category").pluck(:linkable_id) &
      user_guardian.allowed_category_ids
  end

  def visible_sidebar_tags(user_guardian = nil)
    user_guardian ||= guardian

    Tag.browsable(user_guardian).where(
      id: sidebar_section_links.where(linkable_type: "Tag").select(:linkable_id),
    )
  end

  def self.max_password_length
    UserPassword::MAX_PASSWORD_LENGTH
  end

  def self.username_length
    SiteSetting.min_username_length.to_i..SiteSetting.max_username_length.to_i
  end

  def self.normalize_username(username)
    username.to_s.unicode_normalize.downcase if username.present?
  end

  def self.username_available?(username, email = nil, allow_reserved_username: false)
    lower = normalize_username(username)
    return false if !allow_reserved_username && reserved_username?(lower)
    return true if !username_exists?(lower)

    # staged users can use the same username since they will take over the account
    email.present? &&
      User.joins(:user_emails).exists?(
        staged: true,
        username_lower: lower,
        user_emails: {
          primary: true,
          email: email,
        },
      )
  end

  def self.reserved_username?(username)
    username = normalize_username(username)

    return true if SiteSetting.here_mention == username

    SiteSetting.reserved_usernames_map.any? do |reserved|
      username.match?(/\A#{Regexp.escape(reserved.unicode_normalize).gsub('\*', ".*")}\z/)
    end
  end

  def self.editable_user_custom_fields(by_staff: false)
    fields = []
    fields.push(*DiscoursePluginRegistry.self_editable_user_custom_fields)
    fields.push(*DiscoursePluginRegistry.staff_editable_user_custom_fields) if by_staff

    fields.uniq
  end

  def self.allowed_user_custom_fields(guardian)
    fields = []

    fields.push(*DiscoursePluginRegistry.public_user_custom_fields)

    if SiteSetting.public_user_custom_fields.present?
      fields.push(*SiteSetting.public_user_custom_fields.split("|"))
    end

    if guardian.is_staff?
      if SiteSetting.staff_user_custom_fields.present?
        fields.push(*SiteSetting.staff_user_custom_fields.split("|"))
      end

      fields.push(*DiscoursePluginRegistry.staff_user_custom_fields)
    end

    fields.uniq
  end

  def self.human_user_id?(user_id)
    user_id > 0
  end

  def human?
    User.human_user_id?(id)
  end

  def bot?
    !human?
  end

  def interactive_bot?
    bot? && !is_system_user? && super
  end

  def effective_locale
    if SiteSetting.allow_user_locale && locale.present? && I18n.locale_available?(locale)
      locale
    else
      SiteSetting.default_locale
    end
  end

  def bookmarks_of_type(type)
    bookmarks.where(bookmarkable_type: type)
  end

  EMAIL = /([^@]+)@([^\.]+)/
  FROM_STAGED = "from_staged"

  def self.new_from_params(params)
    user = User.new
    user.name = params[:name]
    user.email = params[:email]
    user.password = params[:password]
    user.username = params[:username]
    user
  end

  def unstage!
    if staged
      ActiveRecord::Base.transaction do
        self.staged = false
        self.last_seen_at = nil if !active
        custom_fields[FROM_STAGED] = true
        notifications.destroy_all
        save!
        email_tokens.where(confirmed: true).destroy_all if !active
      end

      DiscourseEvent.trigger(:user_unstaged, self)
    end
  end

  def self.suggest_name(string)
    return "" if string.blank?
    (string[/\A[^@]+/].presence || string[/[^@]+\z/]).tr(".", " ").titleize
  end

  def self.find_by_username_or_email(username_or_email)
    if username_or_email.include?("@")
      find_by_email(username_or_email)
    else
      find_by_username(username_or_email)
    end
  end

  def self.ids_by_username_or_email(values, allow_emails: true)
    emails, usernames = values.partition { |value| allow_emails && value.include?("@") }
    usernames = usernames.index_with { |username| normalize_username(username) }
    emails = emails.index_with { |email| Email.downcase(email) }

    ids = where(username_lower: usernames.values).pluck(:username_lower, :id).to_h
    if emails.present?
      ids.merge!(with_email(emails.values).pluck("lower(user_emails.email)", :id).to_h)
    end

    usernames.merge(emails).transform_values { |key| ids[key] }.compact
  end

  def self.find_by_email(email, primary: false)
    if primary
      with_primary_email(Email.downcase(email)).first
    else
      with_email(Email.downcase(email)).first
    end
  end

  def self.find_by_username(username)
    find_by(username_lower: normalize_username(username))
  end

  def in_any_groups?(group_ids)
    # The :everyone short-circuit means any logged-in user matches a group_list
    # containing group id 0. This conflates "all logged-in users" with "everyone
    # including anon" and is gated behind the granular pseudogroups upcoming
    # change.
    everyone_shortcut =
      group_ids.include?(Group::AUTO_GROUPS[:everyone]) &&
        !SiteSetting.granular_anonymous_and_logged_in_groups_permissions

    logged_in_shortcut = group_ids.include?(Group::AUTO_GROUPS[:logged_in_users])

    return true if everyone_shortcut || logged_in_shortcut

    # Array#intersect? avoids allocating an intersection; it only accepts Arrays.
    group_ids = group_ids.to_a unless group_ids.is_a?(Array)

    # Sometimes the system user doesn't have their auto groups
    # from some strange edge case, this handles it.
    if is_system_user? &&
         (
           Group.auto_groups_between(:admins, :trust_level_4) -
             [Group::AUTO_GROUPS[:anonymous_users]]
         ).intersect?(group_ids)
      return true
    end

    group_ids.intersect?(belonging_to_group_ids)
  end

  def belonging_to_group_ids
    @belonging_to_group_ids ||= group_users.pluck(:group_id)
  end

  def permission_acl
    @permission_acl ||= AccessControlList.matching_user(self).user_acl
  end

  def group_granted_trust_level
    GroupUser.where(user_id: id).includes(:group).maximum("groups.grant_trust_level")
  end

  def visible_groups
    groups.visible_groups(self)
  end

  def enqueue_welcome_message(message_type)
    return unless SiteSetting.send_welcome_message?
    Jobs.enqueue(:send_system_message, user_id: id, message_type: message_type)
  end

  def enqueue_member_welcome_message
    return unless SiteSetting.send_tl1_welcome_message?
    Jobs.enqueue(:send_system_message, user_id: id, message_type: "welcome_tl1_user")
  end

  def enqueue_tl2_promotion_message
    return unless SiteSetting.send_tl2_promotion_message
    Jobs.enqueue(:send_system_message, user_id: id, message_type: "tl2_promotion_message")
  end

  def enqueue_staff_welcome_message(role)
    return unless staff?
    return if is_singular_admin?

    Jobs.enqueue(
      :send_system_message,
      user_id: id,
      message_type: "welcome_staff",
      message_options: {
        role: role.to_s,
      },
    )
  end

  def change_username(new_username, actor = nil)
    UsernameChanger.change(self, new_username, actor)
  end

  def created_topic_count
    stat.topic_count
  end

  alias_method :topic_count, :created_topic_count

  # tricky, we need our bus to be subscribed from the right spot
  def sync_notification_channel_position
    @unread_notifications_by_type = nil
    self.notification_channel_position = MessageBus.last_id("/notification/#{id}")
  end

  def invited_by
    # this is unfortunate, but when an invite is redeemed,
    # any user created by the invite is created *after*
    # the invite's redeemed_at
    invite_redemption_delay = 5.seconds
    used_invite =
      Invite
        .with_deleted
        .joins(:invited_users)
        .where(
          "invited_users.user_id = ? AND invited_users.redeemed_at <= ?",
          id,
          created_at + invite_redemption_delay,
        )
        .first
    used_invite.try(:invited_by)
  end

  def should_validate_email_address?
    !skip_email_validation && !staged?
  end

  def self.email_hash(email)
    Digest::MD5.hexdigest(email.strip.downcase)
  end

  def email_hash
    User.email_hash(email)
  end

  def reload(options = nil)
    @unread_notifications = nil
    @all_unread_notifications_count = nil
    @unread_total_notifications = nil
    @unread_pms = nil
    @unread_bookmarks = nil
    @unread_high_prios = nil
    @ignored_user_ids = nil
    @muted_user_ids = nil
    @belonging_to_group_ids = nil
    @permission_acl = nil
    super
  end

  def ignored_user_ids
    @ignored_user_ids ||= ignored_users.pluck(:id)
  end

  def muted_user_ids
    @muted_user_ids ||= muted_users.pluck(:id)
  end

  def unread_notifications_of_type(notification_type, since: nil)
    # perf critical, much more efficient than AR
    sql = <<~SQL
        SELECT COUNT(*)
          FROM notifications n
     LEFT JOIN topics t ON t.id = n.topic_id
         WHERE t.deleted_at IS NULL
           AND n.notification_type = :notification_type
           AND n.user_id = :user_id
           AND NOT read
           #{since ? "AND n.created_at > :since" : ""}
    SQL

    # to avoid coalesce we do to_i
    DB.query_single(sql, user_id: id, notification_type: notification_type, since: since)[0].to_i
  end

  def unread_notifications_of_priority(high_priority:)
    # perf critical, much more efficient than AR
    sql = <<~SQL
        SELECT COUNT(*)
          FROM notifications n
     LEFT JOIN topics t ON t.id = n.topic_id
         WHERE t.deleted_at IS NULL
           AND n.high_priority = :high_priority
           AND n.user_id = :user_id
           AND NOT read
    SQL

    # to avoid coalesce we do to_i
    DB.query_single(sql, user_id: id, high_priority: high_priority)[0].to_i
  end

  def available_notification_types
    notifications.visible.distinct.pluck(:notification_type)
  end

  MAX_UNREAD_BACKLOG = 400
  def grouped_unread_notifications
    results = DB.query(<<~SQL, user_id: id, limit: MAX_UNREAD_BACKLOG)
      SELECT X.notification_type AS type, COUNT(*) FROM (
        SELECT n.notification_type
        FROM notifications n
        LEFT JOIN topics t ON t.id = n.topic_id
        WHERE t.deleted_at IS NULL
          AND n.user_id = :user_id
          AND NOT n.read
        LIMIT :limit
      ) AS X
      GROUP BY X.notification_type
    SQL
    results.map! { |row| [row.type, row.count] }
    results.to_h
  end

  def unread_high_priority_notifications
    @unread_high_prios ||= unread_notifications_of_priority(high_priority: true)
  end

  def new_personal_messages_notifications_count
    args = {
      user_id: id,
      seen_notification_id: seen_notification_id,
      private_message: Notification.types[:private_message],
    }

    DB.query_single(<<~SQL, args).first
      SELECT COUNT(*)
      FROM notifications
      WHERE user_id = :user_id
      AND id > :seen_notification_id
      AND NOT read
      AND notification_type = :private_message
    SQL
  end

  # PERF: This safeguard is in place to avoid situations where
  # a user with enormous amounts of unread data can issue extremely
  # expensive queries
  MAX_UNREAD_NOTIFICATIONS = 99

  def self.max_unread_notifications
    @max_unread_notifications ||= MAX_UNREAD_NOTIFICATIONS
  end

  def self.max_unread_notifications=(val)
    @max_unread_notifications = val
  end

  def unread_notifications
    @unread_notifications ||=
      begin
        # perf critical, much more efficient than AR
        sql = <<~SQL
        SELECT COUNT(*) FROM (
          SELECT 1 FROM
          notifications n
          LEFT JOIN topics t ON t.id = n.topic_id
           WHERE t.deleted_at IS NULL AND
            n.high_priority = FALSE AND
            n.user_id = :user_id AND
            n.id > :seen_notification_id AND
            NOT read
          LIMIT :limit
        ) AS X
      SQL

        DB.query_single(
          sql,
          user_id: id,
          seen_notification_id: seen_notification_id,
          limit: User.max_unread_notifications,
        )[
          0
        ].to_i
      end
  end

  def all_unread_notifications_count
    @all_unread_notifications_count ||=
      begin
        sql = <<~SQL
        SELECT COUNT(*) FROM (
          SELECT 1 FROM
          notifications n
          LEFT JOIN topics t ON t.id = n.topic_id
           WHERE t.deleted_at IS NULL AND
            n.user_id = :user_id AND
            n.id > :seen_notification_id AND
            NOT read
          LIMIT :limit
        ) AS X
      SQL

        DB.query_single(
          sql,
          user_id: id,
          seen_notification_id: seen_notification_id,
          limit: User.max_unread_notifications,
        )[
          0
        ].to_i
      end
  end

  def total_unread_notifications
    @unread_total_notifications ||= notifications.where("read = false").count
  end

  def reviewable_count
    Reviewable.list_for(self, include_claimed_by_others: false).count
  end

  def bump_last_seen_notification!
    query = notifications.visible
    query = query.where("notifications.id > ?", seen_notification_id) if seen_notification_id
    if max_notification_id = query.maximum(:id)
      self
        .class
        .where(id:)
        .where("seen_notification_id < ?", max_notification_id)
        .update_all(seen_notification_id: max_notification_id)
      self.seen_notification_id = max_notification_id
      clear_attribute_changes([:seen_notification_id])
      true
    else
      false
    end
  end

  def bump_last_seen_reviewable!
    query = Reviewable.unseen_list_for(self, preload: false)

    query = query.where("reviewables.id > ?", last_seen_reviewable_id) if last_seen_reviewable_id
    max_reviewable_id = query.maximum(:id)

    if max_reviewable_id
      update!(last_seen_reviewable_id: max_reviewable_id)
      publish_reviewable_counts
    end
  end

  def publish_reviewable_counts(extra_data = nil)
    data = {
      reviewable_count: reviewable_count,
      unseen_reviewable_count: Reviewable.unseen_reviewable_count(self),
    }
    data.merge!(extra_data) if extra_data.present?
    MessageBus.publish("/reviewable_counts/#{id}", data, user_ids: [id])
  end

  def read_first_notification?
    seen_notification_id != 0 || user_option.skip_new_user_tips
  end

  NOTIFICATIONS_STATE_LOCK_SECONDS = 5

  def publish_notifications_state
    return if !interactive_bot? && !allow_live_notifications?

    DistributedMutex.synchronize(
      "notifications_state_#{id}",
      validity: NOTIFICATIONS_STATE_LOCK_SECONDS,
    ) { publish_stored_notifications_state }
  rescue Discourse::ReadOnly
    publish_stored_notifications_state
  end

  def publish_do_not_disturb(ends_at: nil)
    MessageBus.publish("/do-not-disturb/#{id}", { ends_at: ends_at&.httpdate }, user_ids: [id])
  end

  def publish_user_status(status)
    if status
      payload = {
        description: status.description,
        emoji: status.emoji,
        ends_at: status.ends_at&.iso8601,
      }
    else
      payload = nil
    end

    if Guardian.new.can_see_user_status?(self)
      MessageBus.publish(
        "/user-status",
        { id => payload },
        group_ids: [Group::AUTO_GROUPS[:trust_level_0]],
      )
    elsif guardian.can_see_user_status?(self)
      MessageBus.publish(
        "/user-status",
        { id => payload },
        user_ids: [id],
        group_ids: [Group::AUTO_GROUPS[:staff]],
      )
    end
  end

  def password=(pw)
    # special case for passwordless accounts
    return if pw.blank?

    if user_password
      user_password.password = pw
    else
      build_user_password(password: pw)
    end
    @raw_password = pw # still required to maintain compatibility with usage of password-related User interface
  end

  def can_remove_password?
    associated_accounts.present? || passkey_credential_ids.present?
  end

  def remove_password
    raise Discourse::InvalidAccess if !can_remove_password?

    # Removing a password restores the nil salt that login tokens issued while
    # the account was passwordless are bound to, so wait until any issued
    # before this password was added have expired.
    if user_password && user_password.created_at > ONE_TIME_PASSWORD_LIFETIME.ago
      raise Discourse::InvalidAccess.new(
              nil,
              nil,
              custom_message: "remove_password_too_soon",
              custom_message_params: {
                count: ONE_TIME_PASSWORD_LIFETIME.in_minutes.to_i,
              },
            )
    end

    user_password.destroy if user_password
  end

  def password
    "" # so that validator doesn't complain that a password attribute doesn't exist
  end

  def password_hash
    Discourse.deprecate(
      "User#password_hash is deprecated, use UserPassword#password_hash instead.",
      drop_from: "3.3",
      raise_error: false,
    )
    user_password&.password_hash
  end

  def password_algorithm
    Discourse.deprecate(
      "User#password_algorithm is deprecated, use UserPassword#password_algorithm instead.",
      drop_from: "3.3",
      raise_error: false,
    )
    user_password&.password_algorithm
  end

  def salt
    Discourse.deprecate(
      "User#password_salt is deprecated, use UserPassword#password_salt instead.",
      drop_from: "3.3",
      raise_error: false,
    )
    user_password&.password_salt
  end

  # Indicate that this is NOT a passwordless account for the purposes of validation
  def password_required!
    @password_required = true
  end

  def password_required?
    !!@password_required
  end

  def password_validation_required?
    password_required? || @raw_password.present?
  end

  def has_password?
    user_password ? true : false
  end

  def password_validator
    PasswordValidator.new(attributes: :password).validate_each(self, :password, @raw_password)
  end

  def password_expired?(password)
    return false unless user_password&.password_expired_at
    user_password.matches_password?(password)
  end

  def confirm_password?(password)
    return false if !user_password
    user_password.confirm_password?(password)
  end

  def new_user_posting_on_first_day?
    return false if staff?
    return false if trust_level >= TrustLevel[2]
    return false if created_at <= 24.hours.ago
    true
  end

  def first_day_topics_limit
    if trust_level == TrustLevel[1]
      SiteSetting.tl1_max_topics_in_first_day
    else
      SiteSetting.max_topics_in_first_day
    end
  end

  def first_day_replies_limit
    if trust_level == TrustLevel[1]
      SiteSetting.tl1_max_replies_in_first_day
    else
      SiteSetting.max_replies_in_first_day
    end
  end

  def new_user?
    (created_at >= 24.hours.ago || trust_level == TrustLevel[0]) && trust_level < TrustLevel[2] &&
      !staff?
  end

  def seen_before?
    last_seen_at.present?
  end

  def unverified_registration?
    !active_in_database && last_seen_at_in_database.blank? &&
      !email_tokens
        .where(confirmed: true)
        .where("scope IS DISTINCT FROM ?", EmailToken.scopes[:email_update])
        .exists?
  end

  def unverified_registration_password?
    unverified_registration? && user_password.present?
  end

  def seen_since?(datetime)
    seen_before? && last_seen_at >= datetime
  end

  def create_visit_record!(date, opts = {})
    visit =
      user_visits.create!(
        visited_at: date,
        posts_read: opts[:posts_read] || 0,
        mobile: opts[:mobile] || false,
      )
    user_stat.update_column(:days_visited, user_stat.days_visited + 1)
    visit
  end

  def visit_record_for(date)
    user_visits.find_by(visited_at: date)
  end

  def update_visit_record!(date)
    create_visit_record!(date) unless visit_record_for(date)
  rescue ActiveRecord::RecordNotUnique
    # concurrent "Updating Last Seen" defer block already inserted
  end

  def update_timezone_if_missing(timezone)
    return if timezone.blank? || !TimezoneValidator.valid?(timezone)

    # we only want to update the user's timezone if they have not set it themselves
    UserOption.where(user_id: id, timezone: nil).update_all(timezone: timezone)
  end

  def update_posts_read!(num_posts, opts = {})
    now = opts[:at] || Time.zone.now
    _retry = opts[:retry] || false

    if user_visit = visit_record_for(now.to_date)
      user_visit.posts_read += num_posts
      user_visit.mobile = true if opts[:mobile]
      user_visit.save
      user_visit
    else
      begin
        create_visit_record!(now.to_date, posts_read: num_posts, mobile: opts.fetch(:mobile, false))
      rescue ActiveRecord::RecordNotUnique
        if !_retry
          update_posts_read!(num_posts, opts.merge(retry: true))
        else
          raise
        end
      end
    end
  end

  def self.update_ip_address!(user_id, new_ip:, old_ip:)
    can_update_ip_address =
      DiscoursePluginRegistry.apply_modifier(:user_can_update_ip_address, user_id: user_id)
    return if !can_update_ip_address

    unless old_ip == new_ip || new_ip.blank?
      DB.exec(<<~SQL, user_id: user_id, ip_address: new_ip)
        UPDATE users
        SET ip_address = :ip_address
        WHERE id = :user_id
      SQL

      if SiteSetting.keep_old_ip_address_count > 0
        DB.exec(<<~SQL, user_id: user_id, ip_address: new_ip, current_timestamp: Time.zone.now)
        INSERT INTO user_ip_address_histories (user_id, ip_address, created_at, updated_at)
        VALUES (:user_id, :ip_address, :current_timestamp, :current_timestamp)
        ON CONFLICT (user_id, ip_address)
        DO
          UPDATE SET updated_at = :current_timestamp
        SQL

        DB.exec(<<~SQL, user_id: user_id, offset: SiteSetting.keep_old_ip_address_count)
        DELETE FROM user_ip_address_histories
        WHERE id IN (
          SELECT
            id
          FROM user_ip_address_histories
          WHERE user_id = :user_id
          ORDER BY updated_at DESC
          OFFSET :offset
        )
        SQL
      end
    end
  end

  def update_ip_address!(new_ip_address)
    User.update_ip_address!(id, new_ip: new_ip_address, old_ip: ip_address)
  end

  def self.last_seen_redis_key(user_id, now)
    now_date = now.to_date
    "user:#{user_id}:#{now_date}"
  end

  def last_seen_redis_key(now)
    User.last_seen_redis_key(id, now)
  end

  def clear_last_seen_cache!(now = Time.zone.now)
    Discourse.redis.del(last_seen_redis_key(now))
  end

  def self.should_update_last_seen?(user_id, now = Time.zone.now)
    return true if SiteSetting.active_user_rate_limit_secs <= 0

    Discourse.redis.set(
      last_seen_redis_key(user_id, now),
      "1",
      nx: true,
      ex: SiteSetting.active_user_rate_limit_secs,
    )
  end

  def update_last_seen!(now = Time.zone.now, force: false)
    if !force
      return if !User.should_update_last_seen?(id, now)
    end

    previous_seen_at = last_seen_at
    update_previous_visit(now)
    # using update_column to avoid the AR transaction
    update_column(:last_seen_at, now)
    update_column(:first_seen_at, now) unless first_seen_at

    DiscourseEvent.trigger(:user_seen, self, previous_seen_at)
  end

  def self.gravatar_template(email)
    "//#{SiteSetting.gravatar_base_url}/avatar/#{email_hash(email)}.png?s={size}&r=pg&d=identicon"
  end

  # Don't pass this up to the client - it's meant for server side use
  # This is used in
  #   - self oneboxes in open graph data
  #   - emails
  def small_avatar_url
    avatar_template_url.gsub("{size}", "45")
  end

  def avatar_template_url
    UrlHelper.schemaless UrlHelper.absolute avatar_template
  end

  def self.username_hash(username)
    result = 0
    username.each_codepoint do |cp|
      result = (((result << 5) - result) + cp) & 0xFFFFFFFF
      result -= 0x100000000 if result >= 0x80000000
    end
    result.abs
  end

  def self.default_template(username)
    if SiteSetting.default_avatars.present?
      urls = SiteSetting.default_avatars.split("\n")
      return urls[username_hash(username) % urls.size] if urls.present?
    end

    system_avatar_template(username)
  end

  def self.avatar_template(username, uploaded_avatar_id)
    username ||= ""
    return default_template(username) if !uploaded_avatar_id
    hostname = RailsMultisite::ConnectionManagement.current_hostname
    UserAvatar.local_avatar_template(hostname, username.downcase, uploaded_avatar_id)
  end

  def self.system_avatar_template(username)
    normalized_username = normalize_username(username)

    # TODO it may be worth caching this in a distributed cache, should be benched
    if SiteSetting.external_system_avatars_url.present?
      url = SiteSetting.external_system_avatars_url.dup
      url = +"#{Discourse.base_path}#{url}" unless url =~ %r{\Ahttps?://}
      url.gsub! "{color}", letter_avatar_color(normalized_username)
      url.gsub! "{username}", UrlHelper.encode_component(username)
      url.gsub! "{first_letter}",
                UrlHelper.encode_component(normalized_username.grapheme_clusters.first)
      url.gsub! "{hostname}", Discourse.current_hostname
      url
    else
      "#{Discourse.base_path}/letter_avatar/#{normalized_username}/{size}/#{LetterAvatar.version}.png"
    end
  end

  LETTER_AVATAR_HEX_COLORS =
    LetterAvatar::COLORS.map { |r, g, b| format("%02x%02x%02x", r, g, b) }.freeze
  private_constant :LETTER_AVATAR_HEX_COLORS

  def self.letter_avatar_color(username)
    username ||= ""
    if SiteSetting.restrict_letter_avatar_colors.present?
      hex_length = 6
      colors = SiteSetting.restrict_letter_avatar_colors
      length = colors.count("|") + 1
      num = color_index(username, length)
      index = (num * hex_length) + num
      colors[index, hex_length]
    else
      LETTER_AVATAR_HEX_COLORS[color_index(username, LETTER_AVATAR_HEX_COLORS.length)]
    end
  end

  def self.color_index(username, length)
    (Digest::MD5.digest(username).unpack1("Q>") >> 4) % length
  end

  def is_system_user?
    id == Discourse::SYSTEM_USER_ID
  end

  def avatar_template
    use_small_logo =
      is_system_user? && SiteSetting.logo_small && SiteSetting.use_site_small_logo_as_system_avatar

    if use_small_logo
      Discourse.store.cdn_url(SiteSetting.logo_small.url)
    else
      self.class.avatar_template(username, uploaded_avatar_id)
    end
  end

  def custom_avatar_template
    user_avatar&.custom_avatar_template
  end

  def find_avatar_upload(upload_id)
    UserAvatar.find_upload_for_user(self, upload_id)
  end

  def pick_avatar!(upload_id, type: :current)
    UserAvatar.pick_for_user!(self, upload_id, type: type)
  end

  def remove_avatar!(actor)
    return unless UserAvatar.remove_for_user!(self)

    StaffActionLogger.new(actor).log_removed_avatar(self)
  end

  # The following count methods are somewhat slow - definitely don't use them in a loop.
  # They might need to be denormalized
  def like_count
    UserAction.where(user_id: id, action_type: UserAction::WAS_LIKED).count
  end

  def like_given_count
    UserAction.where(user_id: id, action_type: UserAction::LIKE).count
  end

  def post_count
    stat.post_count
  end

  def post_edits_count
    stat.post_edits_count
  end

  def increment_post_edits_count
    stat.increment!(:post_edits_count)
  end

  def post_action_type_view
    @post_action_type_view ||= PostActionTypeView.new
  end

  def flags_given_count
    PostAction.where(
      user_id: id,
      post_action_type_id: post_action_type_view.flag_types_without_additional_message.values,
    ).count
  end

  def warnings_received_count
    user_warnings.count
  end

  def flags_received_count
    posts
      .includes(:post_actions)
      .where(
        "post_actions.post_action_type_id" =>
          post_action_type_view.flag_types_without_additional_message.values,
      )
      .count
  end

  def private_topics_count
    topics_allowed.where(archetype: Archetype.private_message).count
  end

  def posted_too_much_in_topic?(topic_id)
    # Does not apply to staff and non-new members...
    return false if staff? || (trust_level != TrustLevel[0])
    # ... your own topics or in private messages
    topic = Topic.where(id: topic_id).first
    return false if topic.try(:private_message?) || (topic.try(:user_id) == id)

    last_action_in_topic = UserAction.last_action_in_topic(id, topic_id)
    since_reply = Post.where(user_id: id, topic_id: topic_id)
    since_reply = since_reply.where("id > ?", last_action_in_topic) if last_action_in_topic

    (since_reply.count >= SiteSetting.newuser_max_replies_per_topic)
  end

  def delete_posts_in_batches(guardian, batch_size = 20)
    raise Discourse::InvalidAccess unless guardian.can_delete_all_posts? self

    reviewable_ids = Reviewable.created_solely_by(self).pluck(:id)
    ReviewableNote.where(reviewable_id: reviewable_ids).delete_all
    Reviewable.where(id: reviewable_ids).delete_all

    posts
      .order("post_number desc")
      .limit(batch_size)
      .each { |p| PostDestroyer.new(guardian.user, p).destroy }
  end

  def suspended?
    !!(suspended_till && suspended_till > Time.zone.now)
  end

  def silenced_till
    main_user_record[:silenced_till]
  end

  def silenced?
    !!(silenced_till && silenced_till > Time.zone.now)
  end

  def self.format_penalty_reason(details)
    return if details.blank?
    sanitize_staff_reason(details).split("<br>").first
  end

  def self.sanitize_staff_reason(text)
    STAFF_REASON_SANITIZER.sanitize(
      PrettyText.cleanup(text.gsub("\n", "<br>")),
      tags: STAFF_REASON_ALLOWED_TAGS,
      attributes: STAFF_REASON_ALLOWED_ATTRIBUTES,
    )
  end

  def silenced_record
    user_histories.where(action: UserHistory.actions[:silence_user]).order("id DESC").first
  end

  def full_silence_reason
    full_penalty_reason(silenced_record) if silenced?
  end

  def silence_reason
    full_silence_reason&.split("<br>")&.first
  end

  def silenced_at
    silenced_record.try(:created_at) if silenced?
  end

  def silenced_forever?
    silenced_till > 100.years.from_now
  end

  def suspend_record
    user_histories.where(action: UserHistory.actions[:suspend_user]).order("id DESC").first
  end

  def full_suspend_reason
    full_penalty_reason(suspend_record) if suspended?
  end

  def suspend_reason
    full_suspend_reason&.split("<br>")&.first
  end

  def full_penalty_reason(record)
    text = record&.details
    return if text.blank?
    User.sanitize_staff_reason(text)
  end

  def suspended_message
    return nil unless suspended?

    message = "login.suspended"
    if suspend_reason
      if suspended_forever?
        message = "login.suspended_with_reason_forever"
      else
        message = "login.suspended_with_reason"
      end
    end

    I18n.t(
      message,
      date: I18n.l(suspended_till, format: :date_only),
      reason: Rack::Utils.escape_html(suspend_reason),
    )
  end

  def suspended_forever?
    suspended_till > 100.years.from_now
  end

  # Use this helper to determine if the user has a particular trust level.
  # Takes into account admin, etc.
  def has_trust_level?(level)
    raise InvalidTrustLevel.new("Invalid trust level #{level}") unless TrustLevel.valid?(level)

    admin? || moderator? || staged? || TrustLevel.compare(trust_level, level)
  end

  def has_trust_level_or_staff?(level)
    return admin? if level.to_s == "admin"
    return staff? if level.to_s == "staff"
    has_trust_level?(level.to_i)
  end

  # a touch faster than automatic
  def admin?
    admin
  end

  def guardian
    Guardian.new(self)
  end

  def username_format_validator
    UsernameValidator.perform_validation(
      self,
      "username",
      skip_watched_words: skip_username_watched_words_validation,
    )
  end

  def email_confirmed?
    email_tokens.where(email: email, confirmed: true).present? || email_tokens.empty? ||
      single_sign_on_record&.external_email&.downcase == email
  end

  def activate(activation_email = email, keep_password: false, preserve_associated_account_id: nil)
    email_token = email_tokens.create!(email: activation_email, scope: EmailToken.scopes[:signup])
    EmailToken.confirm(
      email_token.token,
      scope: EmailToken.scopes[:signup],
      keep_password:,
      preserve_associated_account_id:,
    )
    reload
  end

  def deactivate(performed_by)
    update!(active: false)

    if reviewable = ReviewableUser.pending.find_by(target: self)
      reviewable.perform(performed_by, :delete_user)
    end
  end

  def auto_approved?
    approved? && (approved_by_id.blank? || approved_by_id == Discourse::SYSTEM_USER_ID)
  end

  def revoke_approval!
    update!(approved: false, approved_by: nil, approved_at: nil)
  end

  def change_trust_level!(level, opts = nil)
    Promotion.new(self).change_trust_level!(level, opts)
  end

  def readable_name
    name.present? && name != username ? "#{name} (#{username})" : username
  end

  def badge_count
    user_stat&.distinct_badge_count
  end

  def featured_user_badges(limit = nil)
    if limit.nil?
      default_featured_user_badges
    else
      user_badges.grouped_with_count.where("featured_rank <= ?", limit)
    end
  end

  def self.count_by_signup_date(start_date = nil, end_date = nil, group_id = nil)
    result = self

    if start_date && end_date
      result = result.group("date(users.created_at)")
      result = result.where("users.created_at >= ? AND users.created_at <= ?", start_date, end_date)
      result = result.order("date(users.created_at)")
    end

    if group_id
      result = result.joins("INNER JOIN group_users ON group_users.user_id = users.id")
      result = result.where("group_users.group_id = ?", group_id)
    end

    result.count
  end

  def self.count_by_first_post(start_date = nil, end_date = nil)
    result = joins("INNER JOIN user_stats AS us ON us.user_id = users.id")

    if start_date && end_date
      result = result.group("date(us.first_post_created_at)")
      result =
        result.where(
          "us.first_post_created_at > ? AND us.first_post_created_at < ?",
          start_date,
          end_date,
        )
      result = result.order("date(us.first_post_created_at)")
    end

    result.count
  end

  def secure_category_ids
    cats =
      if admin? && !SiteSetting.suppress_secured_categories_from_admin
        Category.unscoped.where(read_restricted: true)
      else
        Category.where(id: secure_categories.select(:id)).or(
          Category.where(
            id:
              CategoryGroup.where(group_id: Group::AUTO_GROUPS[:logged_in_users]).select(
                :category_id,
              ),
          ),
        )
      end

    cats.pluck("categories.id").sort
  end

  # Flag all posts from a user as spam
  def flag_linked_posts_as_spam
    results = []

    disagreed_flag_post_ids =
      PostAction
        .where(post_action_type_id: post_action_type_view.types[:spam])
        .where.not(disagreed_at: nil)
        .pluck(:post_id)

    topic_links
      .includes(:post)
      .where.not(post_id: disagreed_flag_post_ids)
      .each do |tl|
        message =
          I18n.t(
            "flag_reason.spam_hosts",
            base_path: Discourse.base_path,
            locale: SiteSetting.default_locale,
          )
        results << PostActionCreator.create(Discourse.system_user, tl.post, :spam, message: message)
      end

    results
  end

  def has_uploaded_avatar
    uploaded_avatar.present?
  end

  def find_email
    if last_sent_email_address.present? &&
         EmailAddressValidator.valid_value?(last_sent_email_address)
      last_sent_email_address
    else
      email
    end
  end

  def tl3_requirements
    @lq ||= TrustLevel3Requirements.new(self)
  end

  def on_tl3_grace_period?
    return true if SiteSetting.tl3_promotion_min_duration.to_i.days.ago.year < 2013

    UserHistory
      .for(self, :auto_trust_level_change)
      .where("created_at >= ?", SiteSetting.tl3_promotion_min_duration.to_i.days.ago)
      .where(previous_value: TrustLevel[2].to_s)
      .where(new_value: TrustLevel[3].to_s)
      .exists?
  end

  def refresh_avatar
    return if @import_mode

    UserAvatar.refresh_for_user(self)
  end

  def first_post_created_at
    user_stat.try(:first_post_created_at)
  end

  def associated_accounts
    result = []

    Discourse.authenticators.each do |authenticator|
      account_description = authenticator.description_for_user(self)
      unless account_description.empty?
        result << { name: authenticator.name, description: account_description }
      end
    end

    result
  end

  USER_FIELD_PREFIX = "user_field_"

  def user_fields(field_ids = nil)
    fields =
      if field_ids.nil?
        @all_user_field_types ||= UserField.pluck(:id, :field_type)
      else
        UserField.where(id: field_ids).pluck(:id, :field_type)
      end

    fields
      .map do |fid, ftype|
        value =
          if ftype == "confirm"
            !!Helpers::CUSTOM_FIELD_TRUE.include?(custom_fields["#{USER_FIELD_PREFIX}#{fid}"])
          elsif ftype == "number"
            UserField.cast_number(custom_fields["#{USER_FIELD_PREFIX}#{fid}"])
          else
            custom_fields["#{USER_FIELD_PREFIX}#{fid}"]
          end

        [fid.to_s, value]
      end
      .to_h
  end

  def validatable_user_fields_values
    validatable_user_fields.values.join(" ")
  end

  def set_user_field(field_id, value)
    custom_fields["#{USER_FIELD_PREFIX}#{field_id}"] = value
  end

  def apply_watched_words
    validatable_user_fields.each do |id, value|
      field = WordWatcher.censor_text(value)
      field = WordWatcher.replace_text(field)
      set_user_field(id, field)
    end
  end

  def validatable_user_fields
    # only validate fields that contain text content
    @public_user_field_ids ||= UserField.public_fields.user_editable_text_fields.pluck(:id)

    user_fields(@public_user_field_ids)
  end

  def number_of_deleted_posts
    Post.with_deleted.where(user_id: id).where.not(deleted_at: nil).count
  end

  def number_of_flags
    Reviewable.where(target_created_by: self).count
  end

  def number_of_rejected_posts
    goldiload do |ids|
      ReviewableQueuedPost
        .where(status: "rejected", target_created_by_id: ids)
        .group(:target_created_by_id)
        .count
    end || 0
  end

  def number_of_flags_given
    PostAction
      .where(user_id: id)
      .where(disagreed_at: nil)
      .where(post_action_type_id: post_action_type_view.notify_flag_type_ids)
      .count
  end

  def number_of_silencings
    goldiload do |ids|
      UserHistory
        .where(target_user_id: ids, action: UserHistory.actions[:silence_user])
        .group(:target_user_id)
        .count
    end || 0
  end

  def number_of_suspensions
    goldiload do |ids|
      UserHistory
        .where(target_user_id: ids, action: UserHistory.actions[:suspend_user])
        .group(:target_user_id)
        .count
    end || 0
  end

  def create_user_profile
    UserProfile.create!(user_id: id)
  end

  def set_random_avatar
    UserAvatar.assign_random_to_user(self)
  end

  def anonymous?
    SiteSetting.allow_anonymous_mode && trust_level >= 1 && !!anonymous_user_master
  end

  # An inactive or orphaned shadow is still a shadow, even when anonymous mode
  # is disabled. Credential decisions must not use a cached association here.
  def anonymous_shadow?
    AnonymousUser.exists?(user_id: id)
  end

  # Lock separately from self: callers can have unsaved changes. Read the marker
  # even for historical shadows; a nil identity means the master was deleted.
  def with_credential_lock
    User.transaction { User.uncached { yield lock_credential_identity } }
  end

  # A one-time login token is bound to the password salt, so changing the
  # password invalidates it. See #remove_password for a passwordless account.
  def one_time_password_payload
    { user_id: id, password_salt: user_password&.password_salt }.to_json
  end

  def one_time_password_payload_valid?(payload)
    payload["user_id"] == id && payload["password_salt"] == user_password&.password_salt
  end

  def has_connected_apps?
    UserApiKey.active.where(user_id: id).exists? ||
      McpOauthAuthorization.where(user_id: id, revoked_at: nil).exists?
  end

  # Revoke browser sessions, their push subscriptions, and legacy shadow keys.
  # The master's own authorized apps retain their independent lifecycle.
  def revoke_family_sessions!
    with_credential_lock { |identity| revoke_credentials!(family: identity) }
  end

  def is_singular_admin?
    User.where(admin: true).where.not(id: id).human_users.blank?
  end

  def logged_out
    MessageBus.publish "/logout/#{id}", id, user_ids: [id]
    DiscourseEvent.trigger(:user_logged_out, self)
  end

  def log_out!
    PushNotificationPusher.clear_subscriptions(self)
    logged_out
  end

  def logged_in
    DiscourseEvent.trigger(:user_logged_in, self)

    DiscourseEvent.trigger(:user_first_logged_in, self) if !seen_before?
  end

  def set_automatic_groups
    return if !active || staged || !email_confirmed?

    Group
      .where(automatic: false)
      .where("LENGTH(COALESCE(automatic_membership_email_domains, '')) > 0")
      .each do |group|
        domains = group.automatic_membership_email_domains.gsub(".", '\.')

        if email =~ Regexp.new("@(#{domains})$", true) && !group.users.include?(self)
          group.add(self)
          GroupActionLogger.new(Discourse.system_user, group).log_add_user_to_group(self)
        end
      end

    @belonging_to_group_ids = nil
    @permission_acl = nil
  end

  def email
    primary_email&.email
  end

  # Shortcut to set the primary email of the user.
  # Automatically removes any identical secondary emails.
  def email=(new_email)
    if primary_email
      primary_email.email = new_email
    else
      build_primary_email email: new_email, skip_validate_email: !should_validate_email_address?
    end

    if secondary_match =
         user_emails.detect { |ue|
           !ue.primary && Email.downcase(ue.email) == Email.downcase(new_email)
         }
      secondary_match.mark_for_destruction
      primary_email.skip_validate_unique_email = true
    end
  end

  def emails
    user_emails.order("user_emails.primary DESC NULLS LAST").pluck(:email)
  end

  def secondary_emails
    user_emails.secondary.pluck(:email)
  end

  def unconfirmed_emails
    email_change_requests
      .where.not(change_state: EmailChangeRequest.states[:complete])
      .pluck(:new_email)
  end

  RECENT_TIME_READ_THRESHOLD = 60.days

  def self.preload_recent_time_read(users)
    times =
      UserVisit
        .where(user_id: users.map(&:id))
        .where("visited_at >= ?", RECENT_TIME_READ_THRESHOLD.ago)
        .group(:user_id)
        .sum(:time_read)
    users.each { |u| u.preload_recent_time_read(times[u.id] || 0) }
  end

  def preload_recent_time_read(time)
    @recent_time_read = time
  end

  def recent_time_read
    @recent_time_read ||=
      user_visits.where("visited_at >= ?", RECENT_TIME_READ_THRESHOLD.ago).sum(:time_read)
  end

  def from_staged?
    custom_fields[User::FROM_STAGED]
  end

  def mature_staged?
    from_staged? && created_at && created_at < 1.day.ago
  end

  def next_best_title
    group_titles_query = groups.where("groups.title <> ''")
    group_titles_query =
      group_titles_query.order("groups.id = #{primary_group_id} DESC") if primary_group_id
    group_titles_query = group_titles_query.order("groups.primary_group DESC").limit(1)

    if next_best_group_title = group_titles_query.pick(:title)
      return next_best_group_title
    end

    next_best_badge_title = badges.where(allow_title: true).pick(:name)
    next_best_badge_title ? Badge.display_name(next_best_badge_title) : nil
  end

  def create_reviewable
    return unless SiteSetting.must_approve_users? || SiteSetting.invite_only?
    return if approved?

    Jobs.enqueue(:create_user_reviewable, user_id: id)
  end

  def has_more_posts_than?(max_post_count)
    return true if user_stat && (user_stat.topic_count + user_stat.post_count) > max_post_count
    return true if max_post_count < 0

    DB.query_single(<<~SQL, user_id: id).first > max_post_count
      SELECT COUNT(1)
      FROM (
        SELECT 1
        FROM posts p
               JOIN topics t ON (p.topic_id = t.id)
        WHERE p.user_id = :user_id AND
          p.deleted_at IS NULL AND
          t.deleted_at IS NULL AND
          (
            t.archetype <> 'private_message' OR
              EXISTS(
                  SELECT 1
                  FROM topic_allowed_users a
                  WHERE a.topic_id = t.id AND a.user_id > 0 AND a.user_id <> :user_id
                ) OR
              EXISTS(
                  SELECT 1
                  FROM topic_allowed_groups g
                  WHERE g.topic_id = p.topic_id
                )
            )
        LIMIT #{max_post_count + 1}
      ) x
    SQL
  end

  def create_or_fetch_secure_identifier
    return secure_identifier if secure_identifier.present?
    new_secure_identifier = SecureRandom.hex(20)
    update(secure_identifier: new_secure_identifier)
    new_secure_identifier
  end

  def second_factor_security_keys
    security_keys.where(factor_type: UserSecurityKey.factor_types[:second_factor])
  end

  def second_factor_security_key_credential_ids
    second_factor_security_keys.pluck(:credential_id)
  end

  def passkey_credential_ids
    security_keys.where(factor_type: UserSecurityKey.factor_types[:first_factor]).pluck(
      :credential_id,
    )
  end

  def encoded_username(lower: false)
    UrlHelper.encode_component(lower ? username_lower : username)
  end

  def do_not_disturb?
    active_do_not_disturb_timings.exists?
  end

  def active_do_not_disturb_timings
    now = Time.zone.now
    do_not_disturb_timings.where("starts_at <= ? AND ends_at > ?", now, now)
  end

  def do_not_disturb_until
    active_do_not_disturb_timings.maximum(:ends_at)
  end

  def shelved_notifications
    ShelvedNotification.joins(:notification).where("notifications.user_id = ?", id)
  end

  def allow_live_notifications?
    seen_since?(30.days.ago)
  end

  def username_equals_to?(another_username)
    username_lower == User.normalize_username(another_username)
  end

  def relative_url
    "#{Discourse.base_path}/u/#{encoded_username}"
  end

  def full_url
    "#{Discourse.base_url}/u/#{encoded_username}"
  end

  def display_name
    if !SiteSetting.enable_names? || SiteSetting.prioritize_username_in_ux?
      username
    else
      name.presence || username
    end
  end

  def clear_status!
    user_status.destroy! if user_status
    publish_user_status(nil)
  end

  def set_status!(description, emoji, ends_at = nil)
    status = {
      description: description,
      emoji: emoji,
      set_at: Time.zone.now,
      ends_at: ends_at,
      user_id: id,
    }
    validate_status!(status)
    UserStatus.upsert(status)

    reload_user_status
    publish_user_status(user_status)
  end

  def has_status?
    user_status && !user_status.expired?
  end

  def unified_new_enabled?
    upcoming_change_enabled?(:enable_unified_new)
  end

  def populated_required_custom_fields?
    UserField
      .for_all_users
      .pluck(:id)
      .all? { |field_id| custom_fields["#{User::USER_FIELD_PREFIX}#{field_id}"].present? }
  end

  def needs_required_fields_check?
    (required_fields_version || 0) < UserRequiredFieldsVersion.current
  end

  def bump_required_fields_version
    update(required_fields_version: UserRequiredFieldsVersion.current)
  end

  def similar_users
    return User.none if ip_address.blank?

    User.real.where.not(id: id).where(ip_address: ip_address, admin: false, moderator: false)
  end

  def upcoming_change_enabled?(upcoming_change)
    UpcomingChanges.enabled_for_user?(upcoming_change, self)
  end

  def upcoming_change_stats(acting_guardian)
    UpcomingChanges.stats_for_user(user: self, acting_guardian: acting_guardian)
  end

  protected

  def notifications_state
    # publish last notification json with the message so we can apply an update
    notification = notifications.visible.order(created_at: :desc, id: :desc).first
    notification =
      Notification.filter_inaccessible_topic_notifications(guardian, [notification].compact).first
    json = NotificationSerializer.new(notification).as_json if notification

    sql = <<~SQL
       SELECT * FROM (
         SELECT n.id, n.read FROM notifications n
         LEFT JOIN topics t ON n.topic_id = t.id
         WHERE
          t.deleted_at IS NULL AND
          n.high_priority AND
          n.user_id = :user_id AND
          NOT read
        ORDER BY n.id DESC
        LIMIT 20
      ) AS x
      UNION ALL
      SELECT * FROM (
       SELECT n.id, n.read FROM notifications n
       LEFT JOIN topics t ON n.topic_id = t.id
       WHERE
        t.deleted_at IS NULL AND
        (n.high_priority = FALSE OR read) AND
        n.user_id = :user_id
       ORDER BY n.id DESC
       LIMIT 20
      ) AS y
    SQL

    recent = DB.query(sql, user_id: id).map! { |r| [r.id, r.read] }

    payload = {
      unread_notifications: unread_notifications,
      unread_high_priority_notifications: unread_high_priority_notifications,
      read_first_notification: read_first_notification?,
      last_notification: json,
      recent: recent,
      seen_notification_id: seen_notification_id,
    }

    payload[:all_unread_notifications_count] = all_unread_notifications_count
    payload[:grouped_unread_notifications] = grouped_unread_notifications
    payload[:available_notification_types] = available_notification_types
    payload[:new_personal_messages_notifications_count] = new_personal_messages_notifications_count

    payload
  end

  def badge_grant
    BadgeGranter.queue_badge_grant(Badge::Trigger::UserChange, user: self)
  end

  def index_search
    # force is needed as user custom fields are updated using SQL and after_save callback is not triggered
    SearchIndexer.index(self, force: true)
  end

  def clear_global_notice_if_needed
    return if id < 0

    if admin && active && SiteSetting.has_login_hint
      SiteSetting.has_login_hint = false
      SiteSetting.global_notice = ""
    end
  end

  def ensure_in_trust_level_group
    Group.user_trust_level_change!(id, trust_level)
  end

  def create_user_stat
    UserStat.create!(new_since: Time.zone.now, user_id: id)
  end

  def create_user_option
    UserOption.create!(user_id: id)
  end

  def create_email_token
    email_tokens.create!(email: email, scope: EmailToken.scopes[:signup])
  end

  def add_trust_level
    # there is a possibility we did not load trust level column, skip it
    return unless has_attribute? :trust_level
    self.trust_level ||= SiteSetting.default_trust_level
  end

  def update_usernames
    username.unicode_normalize!
    self.username_lower = username.downcase
  end

  USERNAME_EXISTS_SQL = <<~SQL
    (SELECT users.id AS id, true as is_user FROM users
    WHERE users.username_lower = :username)

    UNION ALL

    (SELECT groups.id, false as is_user FROM groups
    WHERE lower(groups.name) = :username)
  SQL

  def self.username_exists?(username)
    username = normalize_username(username)
    DB.exec(User::USERNAME_EXISTS_SQL, username: username) > 0
  end

  def username_validator
    username_format_validator ||
      begin
        if will_save_change_to_username?
          if enforce_username_restrictions &&
               (
                 User.reserved_username?(username) ||
                   UsernameValidator.clashing_with_existing_route?(username)
               )
            errors.add(:username, I18n.t("login.reserved_username"))
          end

          existing =
            DB.query(USERNAME_EXISTS_SQL, username: self.class.normalize_username(username))

          user_id = existing.select { |u| u.is_user }.first&.id
          same_user = user_id && user_id == id

          errors.add(:username, I18n.t(:"user.username.unique")) if existing.present? && !same_user

          errors.add(:username, :same_as_password) if matches_password_or_lowercase?(username)
        end
      end
  end

  def name_validator
    if name.present?
      name_pw = name[0...User.max_password_length]
      errors.add(:name, :same_as_password) if matches_password_or_lowercase?(name_pw)
    end
  end

  def matches_password_or_lowercase?(value)
    user_password&.matches_password?(value) || user_password&.matches_password?(value.downcase)
  end

  def set_default_categories_preferences
    return if staged?

    values = []

    # The following site settings are used to pre-populate default category
    # tracking settings for a user:
    #
    # * default_categories_watching
    # * default_categories_tracking
    # * default_categories_watching_first_post
    # * default_categories_normal
    # * default_categories_muted
    %w[watching watching_first_post tracking normal muted].each do |setting|
      category_ids = SiteSetting.get("default_categories_#{setting}").split("|").map(&:to_i)
      category_ids.each do |category_id|
        next if category_id == 0
        values << {
          user_id: id,
          category_id: category_id,
          notification_level: CategoryUser.notification_levels[setting.to_sym],
        }
      end
    end

    CategoryUser.insert_all(values) if values.present?
  end

  def set_default_tags_preferences
    return if staged?

    values = []

    # The following site settings are used to pre-populate default tag
    # tracking settings for a user:
    #
    # * default_tags_watching
    # * default_tags_tracking
    # * default_tags_watching_first_post
    # * default_tags_muted
    %w[watching watching_first_post tracking muted].each do |setting|
      tag_names = SiteSetting.get("default_tags_#{setting}").split("|")
      now = Time.zone.now

      Tag
        .where(name: tag_names)
        .pluck(:id)
        .each do |tag_id|
          values << {
            user_id: id,
            tag_id: tag_id,
            notification_level: TagUser.notification_levels[setting.to_sym],
            created_at: now,
            updated_at: now,
          }
        end
    end

    TagUser.insert_all(values) if values.present?
  end

  def self.purge_unactivated
    return [] if SiteSetting.purge_unactivated_users_grace_period_days <= 0

    destroyer = UserDestroyer.new(Discourse.system_user)

    User
      .joins(
        "LEFT JOIN user_histories ON user_histories.target_user_id = users.id AND action = #{UserHistory.actions[:deactivate_user]} AND acting_user_id IS NOT NULL",
      )
      .where(active: false)
      .where("users.created_at < ?", SiteSetting.purge_unactivated_users_grace_period_days.days.ago)
      .where("NOT admin AND NOT moderator")
      .where(
        "NOT EXISTS
              (SELECT 1 FROM topic_allowed_users tu JOIN topics t ON t.id = tu.topic_id AND t.user_id > 0 WHERE tu.user_id = users.id LIMIT 1)
            ",
      )
      .where(
        "NOT EXISTS
              (SELECT 1 FROM posts p WHERE p.user_id = users.id LIMIT 1)
            ",
      )
      .where("user_histories.id IS NULL")
      .limit(200)
      .find_each do |user|
        destroyer.destroy(user, context: I18n.t(:purge_reason))
      rescue Discourse::InvalidAccess
        # keep going
      end
  end

  def match_primary_group_changes
    return unless primary_group_id_changed?

    self.title = primary_group&.title if Group.exists?(id: primary_group_id_was, title: title)

    self.flair_group_id = primary_group&.id if flair_group_id == primary_group_id_was
  end

  def self.first_login_admin_id
    User
      .where(admin: true)
      .human_users
      .joins(:user_auth_tokens)
      .order("user_auth_tokens.created_at")
      .pick(:id)
  end

  private

  def discard_unverified_credentials
    return if keep_password_on_activation || !unverified_registration?

    if user_password && !user_password.password_hash_changed?
      user_password.destroy!
      association(:user_password).reset
    end

    user_associated_accounts.where.not(id: verified_associated_account_id).destroy_all
    association(:user_associated_accounts).reset
  end

  def publish_stored_notifications_state
    self.class.uncached do
      stored = self.class.find_by(id:)
      next if !stored

      MessageBus.publish("/notification/#{id}", stored.notifications_state, user_ids: [id])
    end
  end

  # Called inside the transaction that needs the lock. If the master is gone,
  # serialize local cleanup on the orphan itself, but never yield it as a master.
  def lock_credential_identity
    master_id = AnonymousUser.where(user_id: id).pick(:master_user_id)
    identity = User.lock.find_by(id: master_id || id)
    User.lock.find_by(id: id) if master_id && !identity
    identity
  end

  def with_password_change_revocation
    @revoked_connected_apps = nil
    with_credential_lock do |identity|
      next unless yield

      # A shadow shares the lock, but a password change is local maintenance.
      revoke_credentials!(
        family: identity == self ? identity : nil,
        include_connected_apps: revoke_connected_apps_on_password_change,
      )
      email_tokens.where("not expired").update_all(expired: true)
    end
  end

  def clear_raw_password
    @raw_password = nil
    @password_required = false
  end

  def revoke_credentials_before_destroy
    # Hold the same lock as an exchange until the deletion commits. On shadow
    # deletion the dependent associations remove only that shadow's credentials.
    with_credential_lock { |identity| revoke_credentials!(family: identity) if identity == self }
  end

  def revoke_credentials!(family:, include_connected_apps: false)
    # Without a family identity, revoke only credentials owned by this shadow.
    shadow_ids = family ? family.anonymous_user_shadows.pluck(:user_id) : [id]
    user_ids = family ? [family.id, *shadow_ids] : shadow_ids

    UserAuthToken.where(user_id: user_ids).find_each(&:destroy!)
    if shadow_ids.present?
      UserApiKey.where(user_id: shadow_ids, revoked_at: nil).update_all(revoked_at: Time.current)
    end
    revoke_connected_apps!(user_ids:, owner_ids: user_ids - shadow_ids) if include_connected_apps
    PushSubscription.where(user_id: user_ids).delete_all
  end

  # Authorized apps (user API keys and MCP authorizations) as listed under
  # Preferences > Security. Revoking an MCP authorization also stops its
  # outstanding codes, since code exchange checks the authorization.
  def revoke_connected_apps!(user_ids:, owner_ids:)
    now = Time.current
    user_api_keys = UserApiKey.active.where(user_id: owner_ids).update_all(revoked_at: now)

    mcp_authorizations =
      McpOauthAuthorization.where(user_id: user_ids, revoked_at: nil).order(:id).lock.to_a
    mcp_authorizations.each do |authorization|
      authorization.revoke!(by_user: self, reason: "password_reset")
    end

    @revoked_connected_apps = {
      user_api_keys: user_api_keys,
      mcp_authorizations: mcp_authorizations.size,
    }
  end

  def deactivate_anonymous_shadow_users!
    update_anonymous_shadow_users!(active: false)
  end

  def suspend_anonymous_shadow_users!
    update_anonymous_shadow_users!(
      suspended_at: self[:suspended_at] || Time.zone.now,
      suspended_till: self[:suspended_till],
    )
  end

  def deactivated?
    saved_change_to_active? && !active?
  end

  def newly_suspended?
    (saved_change_to_suspended_till? || saved_change_to_suspended_at?) && suspended?
  end

  def update_anonymous_shadow_users!(attributes)
    anonymous_user_shadows
      .includes(:user)
      .find_each do |anonymous_user_shadow|
        shadow = anonymous_user_shadow.user

        User.transaction do
          shadow.update!(attributes)
          anonymous_user_shadow.update!(active: false)
          shadow.user_auth_tokens.destroy_all
        end

        shadow.log_out!
      end
  end

  def main_user_record
    (anonymous? && master_user) ? master_user : self
  end

  def set_default_sidebar_section_links(update: false)
    return if staged? || bot?

    if SiteSetting.default_navigation_menu_categories.present?
      categories_to_update = SiteSetting.default_navigation_menu_categories.split("|")
      categories_to_update =
        DiscoursePluginRegistry.apply_modifier(
          :default_navigation_categories,
          categories_to_update,
          user: self,
        )

      SidebarSectionLinksUpdater.update_category_section_links(
        self,
        category_ids: categories_to_update,
      )
    end

    if SiteSetting.tagging_enabled && SiteSetting.default_navigation_menu_tags.present?
      SidebarSectionLinksUpdater.update_tag_section_links(
        self,
        tag_ids: Tag.where(name: SiteSetting.default_navigation_menu_tags.split("|")).pluck(:id),
      )
    end
  end

  def stat
    user_stat || create_user_stat
  end

  def trigger_user_automatic_group_refresh
    Group.user_trust_level_change!(id, trust_level) if !staged
    true
  end

  def trigger_user_updated_event
    DiscourseEvent.trigger(:user_updated, self, %w[uploaded_avatar_id])
    true
  end

  def check_if_title_is_badged_granted
    if title_changed? && !new_record? && user_profile
      badge_matching_title =
        title &&
          badges.find do |badge|
            badge.allow_title? && (badge.display_name == title || badge.name == title)
          end
      user_profile.update!(granted_title_badge_id: badge_matching_title&.id)
    end
  end

  def previous_visit_at_update_required?(timestamp)
    seen_before? && (last_seen_at < (timestamp - SiteSetting.previous_visit_timeout_hours.hours))
  end

  def update_previous_visit(timestamp)
    update_visit_record!(timestamp.to_date)
    update_column(:previous_visit_at, last_seen_at) if previous_visit_at_update_required?(timestamp)
  end

  def change_display_name
    Jobs.enqueue(:change_display_name, user_id: id, old_name: name_before_last_save, new_name: name)
  end

  def trigger_user_created_event
    DiscourseEvent.trigger(:user_created, self)
    true
  end

  def trigger_user_destroyed_event
    DiscourseEvent.trigger(:user_destroyed, self)
    true
  end

  def set_skip_validate_email
    primary_email.skip_validate_email = !should_validate_email_address? if primary_email

    true
  end

  # Shadowed settings are skipped because their values come from the global config and can't be changed.
  def self.username_site_setting_names(username)
    normalized_username = normalize_username(username)

    SiteSetting.current.filter_map do |name, value|
      next if SiteSetting.type_supervisor.get_type(name) != :username
      next if SiteSetting.shadowed_settings.include?(name)
      name if normalize_username(value) == normalized_username
    end
  end

  # Username settings store a name, so a freed name must not stay there for a new account to claim.
  def rename_in_username_site_settings
    User
      .username_site_setting_names(username_before_last_save)
      .each { |name| SiteSetting.set_and_log(name, username) }
  end

  # Blank behaves like a missing user, whereas some defaults (e.g. "system") would grant more.
  def clear_username_site_settings
    User.username_site_setting_names(username).each { |name| SiteSetting.set_and_log(name, "") }
  end

  def check_site_contact_username
    if (saved_change_to_admin? || saved_change_to_moderator?) &&
         username == SiteSetting.site_contact_username && !staff?
      SiteSetting.set_and_log(:site_contact_username, SiteSetting.defaults[:site_contact_username])
    end
  end

  def self.ensure_consistency!
    DB.exec <<~SQL
      UPDATE users
      SET uploaded_avatar_id = NULL
      WHERE uploaded_avatar_id IN (
        SELECT u1.uploaded_avatar_id FROM users u1
        LEFT JOIN uploads up
          ON u1.uploaded_avatar_id = up.id
        WHERE u1.uploaded_avatar_id IS NOT NULL AND
          up.id IS NULL
      )
    SQL
  end

  def validate_status!(status)
    UserStatus.new(status).validate!
  end
end

# == Schema Information
#
# Table name: users
#
#  id                        :integer          not null, primary key
#  active                    :boolean          default(FALSE), not null
#  admin                     :boolean          default(FALSE), not null
#  approved                  :boolean          default(FALSE), not null
#  approved_at               :datetime
#  date_of_birth             :date
#  first_seen_at             :datetime
#  flag_level                :integer          default(0), not null
#  group_locked_trust_level  :integer
#  interactive_bot           :boolean          default(FALSE), not null
#  ip_address                :inet
#  last_emailed_at           :datetime
#  last_posted_at            :datetime
#  last_seen_at              :datetime
#  locale                    :string(10)
#  manual_locked_trust_level :integer
#  moderator                 :boolean          default(FALSE)
#  name                      :string
#  previous_visit_at         :datetime
#  registration_ip_address   :inet
#  required_fields_version   :integer
#  secure_identifier         :string
#  silenced_till             :datetime
#  staged                    :boolean          default(FALSE), not null
#  suspended_at              :datetime
#  suspended_till            :datetime
#  title                     :string
#  trust_level               :integer          not null
#  username                  :string(60)       not null
#  username_lower            :string(60)       not null
#  views                     :integer          default(0), not null
#  created_at                :datetime         not null
#  updated_at                :datetime         not null
#  approved_by_id            :integer
#  flair_group_id            :integer
#  last_seen_reviewable_id   :integer
#  primary_group_id          :integer
#  seen_notification_id      :bigint           default(0), not null
#  uploaded_avatar_id        :integer
#
# Indexes
#
#  idx_users_admin                    (id) WHERE admin
#  idx_users_ip_address               (ip_address)
#  idx_users_moderator                (id) WHERE moderator
#  index_users_on_last_posted_at      (last_posted_at)
#  index_users_on_last_seen_at        (last_seen_at)
#  index_users_on_secure_identifier   (secure_identifier) UNIQUE
#  index_users_on_uploaded_avatar_id  (uploaded_avatar_id)
#  index_users_on_username            (username) UNIQUE
#  index_users_on_username_lower      (username_lower) UNIQUE
#
