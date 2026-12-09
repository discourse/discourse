# frozen_string_literal: true

class UserSerializer < UserCardSerializer
  include UserTagNotificationsMixin
  include UserSidebarMixin

  STAFF_ONLY_SETTINGS = {
    username: {
      check: ->(guardian, user) { guardian.can_edit_username?(user) },
    },
    profile_header: {
      check: ->(guardian, user) { guardian.can_upload_profile_header?(user) },
      groups: :profile_background_allowed_groups_map,
      data: ->(user) { user.user_profile.profile_background_upload_id.present? },
    },
    card_background: {
      check: ->(guardian, user) { guardian.can_upload_user_card_background?(user) },
      groups: :user_card_background_allowed_groups_map,
      data: ->(user) { user.user_profile.card_background_upload_id.present? },
    },
    ignored_users: {
      check: ->(guardian, _user) { guardian.can_ignore_users? },
      groups: :ignore_allowed_groups_map,
      data: ->(user) { IgnoredUser.exists?(user_id: user.id) },
    },
    muted_users: {
      check: ->(guardian, _user) { guardian.can_mute_users? },
    },
    private_messages: {
      check: ->(guardian, _user) { guardian.can_send_private_messages? },
      groups: :personal_message_enabled_groups_map,
      data: ->(user) do
        !user.user_option.allow_private_messages || user.user_option.enable_allowed_pm_users
      end,
    },
  }

  STAFF_GROUP_IDS = Group::AUTO_GROUPS.values_at(*Group::STAFF_GROUPS)

  attributes :bio_raw,
             :bio_cooked,
             :can_edit,
             :can_edit_avatar,
             :can_upload_avatar,
             :can_edit_username,
             :can_edit_email,
             :can_edit_name,
             :uploaded_avatar_id,
             :has_title_badges,
             :pending_count,
             :profile_view_count,
             :available_profile_flag_ids,
             :pending_profile_flag_id,
             :pending_profile_report_id,
             :pending_profile_report_flag_count,
             :can_report_profile_by_email,
             :can_submit_profile_dsa_notice,
             :second_factor_enabled,
             :second_factor_backup_enabled,
             :second_factor_remaining_backup_codes,
             :associated_accounts,
             :profile_background_upload_url,
             :can_upload_profile_header,
             :can_upload_user_card_background,
             :no_password,
             :show_mcp_authorizations

  has_one :invited_by, embed: :object, serializer: BasicUserSerializer
  has_many :groups, embed: :object, serializer: BasicGroupSerializer
  has_many :group_users, embed: :object, serializer: BasicGroupUserSerializer
  has_one :user_option, embed: :object, serializer: UserOptionSerializer

  def include_user_option?
    can_edit
  end

  staff_attributes :post_count,
                   :topic_count,
                   :can_be_deleted,
                   :can_delete_all_posts,
                   :staff_only_settings

  private_attributes :locale,
                     :muted_category_ids,
                     :regular_category_ids,
                     :watched_tags,
                     :watching_first_post_tags,
                     :tracked_tags,
                     :muted_tags,
                     :tracked_category_ids,
                     :watched_category_ids,
                     :watched_first_post_category_ids,
                     :system_avatar_upload_id,
                     :system_avatar_template,
                     :gravatar_avatar_upload_id,
                     :gravatar_avatar_template,
                     :custom_avatar_upload_id,
                     :custom_avatar_template,
                     :associated_account_avatars,
                     :selected_user_associated_account_id,
                     :has_title_badges,
                     :muted_usernames,
                     :can_mute_users,
                     :ignored_usernames,
                     :can_ignore_users,
                     :allowed_pm_usernames,
                     :mailing_list_posts_per_day,
                     :can_change_bio,
                     :can_change_location,
                     :can_change_website,
                     :can_change_tracking_preferences,
                     :user_api_keys,
                     :user_passkeys,
                     :user_auth_tokens,
                     :user_notification_schedule,
                     :use_logo_small_as_avatar,
                     :sidebar_tags,
                     :sidebar_category_ids,
                     :display_sidebar_tags,
                     :can_pick_theme_with_custom_homepage

  untrusted_attributes :bio_raw, :bio_cooked, :profile_background_upload_url

  ###
  ### ATTRIBUTES
  ###
  #
  def user_notification_schedule
    UserNotificationScheduleSerializer.new(
      object.user_notification_schedule,
      scope: scope,
      root: false,
    ).as_json || UserNotificationSchedule::DEFAULT
  end

  def mailing_list_posts_per_day
    val = Post.estimate_posts_per_day
    [val, SiteSetting.max_emails_per_day_per_user].min
  end

  def groups
    if scope.user == object
      object.groups.order(:id).visible_groups(scope.user)
    else
      object.groups.order(:id).visible_groups(scope.user).members_visible_groups(scope.user)
    end
  end

  def group_users
    object.group_users.order(:group_id)
  end

  def include_group_users?
    user_is_current_user || scope.is_admin?
  end

  def include_associated_accounts?
    user_is_current_user
  end

  def include_second_factor_enabled?
    user_is_current_user || scope.is_admin?
  end

  def second_factor_enabled
    object.totp_enabled? || object.security_keys_enabled?
  end

  def include_second_factor_backup_enabled?
    user_is_current_user
  end

  def second_factor_backup_enabled
    object.backup_codes_enabled?
  end

  def include_second_factor_remaining_backup_codes?
    user_is_current_user && object.backup_codes_enabled?
  end

  def second_factor_remaining_backup_codes
    object.remaining_backup_codes
  end

  def can_change_bio
    !(SiteSetting.enable_discourse_connect && SiteSetting.discourse_connect_overrides_bio)
  end

  def can_change_location
    !(SiteSetting.enable_discourse_connect && SiteSetting.discourse_connect_overrides_location)
  end

  def can_change_website
    !(SiteSetting.enable_discourse_connect && SiteSetting.discourse_connect_overrides_website)
  end

  def can_change_tracking_preferences
    scope.can_change_tracking_preferences?(object)
  end

  def include_show_mcp_authorizations?
    user_is_current_user
  end

  def show_mcp_authorizations
    object.mcp_oauth_authorizations.exists? ||
      DiscourseMcp::Access.eligible_for_exposed_primitive?(object)
  end

  def user_api_keys
    keys =
      object
        .user_api_keys
        .where(revoked_at: nil)
        .map do |k|
          {
            id: k.id,
            application_name: k.client.application_name,
            scopes: k.scopes.map { |s| I18n.t("user_api_key.scopes.#{s.name}") },
            created_at: k.created_at,
            last_used_at: k.last_used_at,
            expires_at: k.expires_at,
          }
        end

    keys.sort! { |a, b| a[:last_used_at].to_time <=> b[:last_used_at].to_time }
    keys.length > 0 ? keys : nil
  end

  def user_auth_tokens
    ActiveModel::ArraySerializer.new(
      UserAuthToken.for_device_list(object, current_login_id: scope.current_login_id),
      each_serializer: UserAuthTokenSerializer,
      scope: scope,
    )
  end

  def user_passkeys
    UserSecurityKey
      .where(user_id: object.id, factor_type: UserSecurityKey.factor_types[:first_factor])
      .order("created_at ASC")
      .map do |usk|
        { id: usk.id, name: usk.name, last_used: usk.last_used, created_at: usk.created_at }
      end
  end

  def include_user_passkeys?
    SiteSetting.enable_passkeys? && user_is_current_user
  end

  def pending_profile_report
    return @pending_profile_report if defined?(@pending_profile_report)

    @pending_profile_report =
      if scope.can_see_review_queue?
        ReviewableFlaggedProfile
          .viewable_by(scope.user, preload: false)
          .pending
          .find_by(target: object.user_profile)
      end
  end

  def available_profile_flag_ids
    return [] if !scope.can_flag_profile?(object) || pending_profile_flag_id

    scope.allowed_profile_flags.ids
  end

  def pending_profile_flag_id
    return @pending_profile_flag_id if defined?(@pending_profile_flag_id)

    @pending_profile_flag_id =
      if scope.user
        ReviewableScore
          .pending
          .where(
            reviewable: ReviewableFlaggedProfile.pending.where(target: object.user_profile),
            user: scope.user,
          )
          .pick(:reviewable_score_type)
      end
  end

  def include_pending_profile_flag_id?
    pending_profile_flag_id.present?
  end

  def pending_profile_report_id
    pending_profile_report.id
  end

  def include_pending_profile_report_id?
    pending_profile_report.present?
  end

  def pending_profile_report_flag_count
    pending_profile_report.reviewable_scores.pending.count
  end

  def include_pending_profile_report_flag_count?
    pending_profile_report.present?
  end

  def can_report_profile_by_email
    scope.can_report_profile_by_email?(object)
  end

  def can_submit_profile_dsa_notice
    scope.can_submit_profile_dsa_notice?(object)
  end

  def bio_raw
    object.user_profile.bio_raw
  end

  def bio_cooked
    object.user_profile.bio_processed
  end

  def can_edit
    return @can_edit if defined?(@can_edit)

    @can_edit = scope.can_edit?(object)
  end

  def can_edit_avatar
    scope.can_edit_avatar?(object)
  end

  def can_upload_avatar
    !scope.is_anonymous? && scope.can_pick_avatar_source?(object, "custom")
  end

  def can_edit_username
    scope.can_edit_username?(object)
  end

  def can_edit_email
    scope.can_edit_email?(object)
  end

  def can_edit_name
    scope.can_edit_name?(object)
  end

  def can_upload_profile_header
    available_setting?(:profile_header)
  end

  def can_upload_user_card_background
    available_setting?(:card_background)
  end

  ###
  ### STAFF ATTRIBUTES
  ###

  def post_count
    object.user_stat.try(:post_count)
  end

  def topic_count
    object.user_stat.try(:topic_count)
  end

  def can_be_deleted
    scope.can_delete_user?(object)
  end

  def can_delete_all_posts
    scope.can_delete_all_posts?(object)
  end

  def staff_only_settings
    return [] if !scope.is_staff? || scope.is_me?(object)

    @staff_only_settings ||=
      STAFF_ONLY_SETTINGS.filter_map do |setting, rule|
        next if restricted_to_staff?(rule[:groups]) && !rule[:data].call(object)
        next if own_settings[setting] || !rule[:check].call(scope, object)

        setting
      end + staff_only_user_fields
  end

  ###
  ### PRIVATE ATTRIBUTES
  ###
  def muted_category_ids
    categories_with_notification_level(:muted)
  end

  def regular_category_ids
    categories_with_notification_level(:regular)
  end

  def tracked_category_ids
    categories_with_notification_level(:tracking)
  end

  def watched_category_ids
    categories_with_notification_level(:watching)
  end

  def watched_first_post_category_ids
    categories_with_notification_level(:watching_first_post)
  end

  def muted_usernames
    MutedUser.where(user_id: object.id).joins(:muted_user).pluck(:username)
  end

  def can_mute_users
    available_setting?(:muted_users)
  end

  def ignored_usernames
    IgnoredUser.where(user_id: object.id).joins(:ignored_user).pluck(:username)
  end

  def can_ignore_users
    available_setting?(:ignored_users)
  end

  def can_send_private_messages
    return super if !can_edit

    available_setting?(:private_messages)
  end

  def allowed_pm_usernames
    AllowedPmUser.where(user_id: object.id).joins(:allowed_pm_user).pluck(:username)
  end

  def system_avatar_upload_id
    # should be left blank
  end

  def system_avatar_template
    User.default_template(object.username)
  end

  def include_gravatar_avatar_upload_id?
    can_edit && object.user_avatar&.gravatar_upload_id
  end

  def gravatar_avatar_upload_id
    object.user_avatar.gravatar_upload_id
  end

  def include_gravatar_avatar_template?
    include_gravatar_avatar_upload_id?
  end

  def gravatar_avatar_template
    User.avatar_template(object.username, object.user_avatar.gravatar_upload_id)
  end

  def include_custom_avatar_upload_id?
    can_edit && object.user_avatar&.custom_upload_id
  end

  def custom_avatar_upload_id
    object.user_avatar.custom_upload_id
  end

  def include_custom_avatar_template?
    include_custom_avatar_upload_id?
  end

  def associated_account_avatars
    object
      .user_associated_accounts
      .joins(:avatar_upload)
      .where(provider_name: Discourse.enabled_authenticators.map(&:name))
      .map do |account|
        {
          id: account.id,
          name: account.provider_name,
          upload_id: account.avatar_upload_id,
          avatar_template: User.avatar_template(object.username, account.avatar_upload_id),
        }
      end
  end

  def selected_user_associated_account_id
    object.user_avatar&.selected_user_associated_account_id
  end

  def has_title_badges
    object.badges.where(allow_title: true).exists?
  end

  def pending_count
    0
  end

  def profile_view_count
    object.user_profile.views
  end

  def profile_background_upload_url
    object.profile_background_upload&.url
  end

  def use_logo_small_as_avatar
    object.is_system_user? && SiteSetting.logo_small &&
      SiteSetting.use_site_small_logo_as_system_avatar
  end

  def can_pick_theme_with_custom_homepage
    ThemeModifierHelper.new(theme_ids: Theme.enabled_theme_and_component_ids).custom_homepage
  end

  def no_password
    true
  end

  def include_no_password?
    (user_is_current_user || scope.is_staff?) && !object.has_password?
  end

  private

  def available_setting?(setting)
    return false if !can_edit

    own_settings[setting] || staff_only_settings.include?(setting)
  end

  def own_settings
    @own_settings ||=
      begin
        guardian = scope.is_me?(object) ? scope : object.guardian
        STAFF_ONLY_SETTINGS.transform_values { |rule| rule[:check].call(guardian, object) }
      end
  end

  def staff_only_user_fields
    return [] if object.staff?

    UserField.where(editable: false).pluck(:id).map { |id| :"user_field_#{id}" }
  end

  def restricted_to_staff?(groups)
    groups.present? && (SiteSetting.public_send(groups) - STAFF_GROUP_IDS).empty?
  end

  def custom_field_keys
    fields = super

    fields += DiscoursePluginRegistry.serialized_current_user_fields.to_a if scope.can_edit?(object)

    fields
  end
end
