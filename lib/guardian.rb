# frozen_string_literal: true

require "guardian/bookmark_guardian"
require "guardian/category_guardian"
require "guardian/ensure_magic"
require "guardian/group_guardian"
require "guardian/invite_guardian"
require "guardian/flag_guardian"
require "guardian/permalink_guardian"
require "guardian/post_guardian"
require "guardian/post_revision_guardian"
require "guardian/sidebar_guardian"
require "guardian/staff_action_log_guardian"
require "guardian/tag_guardian"
require "guardian/topic_guardian"
require "guardian/upload_guardian"
require "guardian/user_guardian"
require "guardian/localization_guardian"

# The guardian is responsible for confirming access to various site resources and operations
class Guardian
  include BookmarkGuardian
  include CategoryGuardian
  include EnsureMagic
  include FlagGuardian
  include GroupGuardian
  include InviteGuardian
  include PermalinkGuardian
  include PostGuardian
  include PostRevisionGuardian
  include LocalizationGuardian
  include SidebarGuardian
  include StaffActionLogGuardian
  include TagGuardian
  include TopicGuardian
  include UploadGuardian
  include UserGuardian

  class AnonymousUser
    def blank?
      true
    end

    def admin?
      false
    end

    def staff?
      false
    end

    def moderator?
      false
    end

    def anonymous?
      true
    end

    def approved?
      false
    end

    def staged?
      false
    end

    def silenced?
      false
    end

    def is_system_user?
      false
    end

    def bot?
      false
    end

    def secure_category_ids
      []
    end

    def groups
      []
    end

    def has_trust_level?(level)
      false
    end

    def has_trust_level_or_staff?(level)
      false
    end

    def email
      nil
    end

    def whisperer?
      false
    end

    def in_any_groups?(group_ids)
      if !SiteSetting.granular_anonymous_and_logged_in_groups_permissions
        return(
          group_ids.include?(Group::AUTO_GROUPS[:everyone]) ||
            group_ids.include?(Group::AUTO_GROUPS[:anonymous_users])
        )
      end

      group_ids.include?(Group::AUTO_GROUPS[:anonymous_users])
    end

    def permission_acl
      @permission_acl ||= AccessControlList.matching_user(nil).user_acl
    end
  end

  attr_reader :request

  def initialize(user = nil, request = nil)
    @user = user.presence || Guardian::AnonymousUser.new
    @request = request
  end

  def user
    @user.presence
  end
  alias current_user user

  def anonymous?
    !authenticated?
  end

  def authenticated?
    @user.present?
  end

  def is_admin?
    @user.admin?
  end

  def is_staff?
    @user.staff?
  end

  def is_moderator?
    @user.moderator?
  end

  def is_whisperer?
    @user.whisperer?
  end

  def is_category_group_moderator?(category)
    return false if !category
    moderated_category_ids.include?(category.id)
  end

  EMPTY_CATEGORY_ID_SET = Set.new.freeze
  private_constant :EMPTY_CATEGORY_ID_SET

  def moderated_category_ids
    return EMPTY_CATEGORY_ID_SET if !category_moderation_allowed?

    @moderated_category_ids ||= category_group_moderator_ids
  end

  def is_silenced?
    @user.silenced?
  end

  def is_developer?
    @user &&
      (
        Rails.env.development? || (is_admin? && Developer.user_ids.include?(@user.id)) ||
          Developer.configured_email?(@user.email)
      )
  end

  def is_staged?
    @user.staged?
  end

  def is_anonymous?
    @user.anonymous?
  end

  def has_acl_permission?(target, permission)
    has_any_acl_permission?(target, [permission])
  end

  def has_any_acl_permission?(target, permissions)
    if Acl::Inheritance.can_inherit_grants?(target.class)
      has_inherited_acl_permission?(target.class, target.id, permissions)
    else
      @user.permission_acl.has_any_target_permission?(target, permissions)
    end
  end

  def is_acl_owner?(target)
    has_acl_permission?(target, Acl::Permissions::OWNER)
  end

  def can_manage_acl_owner?(target)
    authenticated? && (is_admin? || is_acl_owner?(target))
  end

  def target_ids_with_acl_permission(target_klass, permission)
    target_ids_with_any_acl_permissions(target_klass, [permission])
  end

  def target_ids_with_any_acl_permissions(target_klass, permissions)
    if Acl::Inheritance.can_inherit_grants?(target_klass)
      return [] if Array.wrap(permissions).empty?
      Acl::Inheritance.new(target_klass).target_ids(user, permissions).pluck(:checked_target_id)
    else
      @user.permission_acl.target_ids_with_any_permissions(target_klass, permissions)
    end
  end

  def preload_inherited_acl_permissions(target_klass, ids)
    return if !Acl::Inheritance.can_inherit_grants?(target_klass)

    @inherited_acl_permissions ||= {}
    cached = (@inherited_acl_permissions[target_klass] ||= {})
    missing = ids.compact.uniq - cached.keys
    return if missing.empty?

    missing.each { |id| cached[id] = Set.new }

    Acl::Inheritance
      .new(target_klass, targets: target_klass.where(id: missing))
      .effective_permissions(user)
      .distinct
      .pluck(:checked_target_id, :permission)
      .each { |id, permission| cached[id].add(permission) }
  end

  def in_any_groups?(group_ids)
    @user.in_any_groups?(group_ids)
  end

  def can_search?
    authenticated? || SiteSetting.allow_anonymous_search
  end

  # Can the user see the object?
  def can_see?(obj)
    if obj
      see_method = method_name_for :see, obj
      see_method && public_send(see_method, obj)
    end
  end

  def can_create?(klass, parent = nil)
    return false unless authenticated? && klass

    # If no parent is provided, we look for a can_create_klass?
    # custom method.
    #
    # If a parent is provided, we look for a method called
    # can_create_klass_on_parent?
    target = klass.name.underscore
    if parent.present?
      return false unless can_see?(parent)
      target << "_on_#{parent.class.name.underscore}"
    end
    create_method = :"can_create_#{target}?"

    return public_send(create_method, parent) if respond_to?(create_method)

    true
  end

  def can_enable_safe_mode?
    SiteSetting.enable_safe_mode? || is_staff?
  end

  # Can the user edit the obj
  def can_edit?(obj)
    can_do?(:edit, obj)
  end

  # Can we delete the object
  def can_delete?(obj)
    can_do?(:delete, obj)
  end

  def can_permanently_delete?(obj)
    can_do?(:permanently_delete, obj)
  end

  def can_moderate?(obj)
    obj && authenticated? && !is_silenced? &&
      (
        is_staff? ||
          (obj.is_a?(Topic) && @user.has_trust_level?(TrustLevel[4]) && can_see_topic?(obj))
      )
  end

  def can_see_flags?(obj)
    is_staff? && can_moderate?(obj)
  end

  def can_delete_all_posts_and_topics?
    @user.in_any_groups?(SiteSetting.delete_all_posts_and_topics_allowed_groups_map)
  end

  def can_tag?(topic)
    return false if topic.blank?

    topic.private_message? ? can_tag_pms? : can_tag_topics?
  end

  def can_see_tags?(topic)
    SiteSetting.tagging_enabled && topic.present? && (!topic.private_message? || can_tag_pms?)
  end

  def can_send_activation_email?(user)
    user && is_staff? && !SiteSetting.must_approve_users?
  end

  def can_grant_badges?(_user)
    SiteSetting.enable_badges && is_staff?
  end

  def can_delete_reviewable_queued_post?(reviewable)
    return false if reviewable.blank?
    return false if !authenticated?
    return false if !reviewable.pending?
    return true if is_api? && is_admin?

    reviewable.target_created_by_id == @user.id
  end

  def can_see_group?(group)
    group.present? && can_see_groups?([group])
  end

  def can_see_group_members?(group)
    return false if group.blank?
    return true if is_admin? || group.members_visibility_level == Group.visibility_levels[:public]
    return true if is_staff? && group.members_visibility_level == Group.visibility_levels[:staff]
    return true if is_staff? && group.members_visibility_level == Group.visibility_levels[:members]
    if authenticated? && group.members_visibility_level == Group.visibility_levels[:logged_on_users]
      return true
    end
    return false if user.blank?

    return false unless membership = GroupUser.find_by(group_id: group.id, user_id: user.id)
    return true if membership.owner

    return false if group.members_visibility_level == Group.visibility_levels[:owners]
    return false if group.members_visibility_level == Group.visibility_levels[:staff]

    true
  end

  def can_see_group_and_members?(group)
    can_see_group?(group) && can_see_group_members?(group)
  end

  def can_see_groups?(groups)
    return false if groups.blank?
    if is_admin? || groups.all? { |g| g.visibility_level == Group.visibility_levels[:public] }
      return true
    end
    if is_staff? && groups.all? { |g| g.visibility_level == Group.visibility_levels[:staff] }
      return true
    end
    if is_staff? && groups.all? { |g| g.visibility_level == Group.visibility_levels[:members] }
      return true
    end
    if authenticated? &&
         groups.all? { |g| g.visibility_level == Group.visibility_levels[:logged_on_users] }
      return true
    end
    return false if user.blank?

    memberships = GroupUser.where(group: groups, user_id: user.id).pluck(:owner)
    return false if memberships.size < groups.size
    return true if memberships.all? # owner of all groups

    return false if groups.all? { |g| g.visibility_level == Group.visibility_levels[:owners] }
    return false if groups.all? { |g| g.visibility_level == Group.visibility_levels[:staff] }

    true
  end

  def can_see_groups_members?(groups)
    return false if groups.blank?

    requested_group_ids = groups.map(&:id) # Can't use pluck, groups could be a regular array
    matching_group_ids =
      Group.where(id: requested_group_ids).members_visible_groups(user).pluck(:id)

    matching_group_ids.sort == requested_group_ids.sort
  end

  # Can we impersonate this user?
  def can_impersonate?(target)
    GlobalSetting.allow_impersonation && target &&
      # You must be an admin to impersonate
      is_admin? &&
      # You may not impersonate other admins unless you are a dev
      (!target.admin? || is_developer?)

    # Additionally, you may not impersonate yourself;
    # but the two tests for different admin statuses
    # make it impossible to be the same user.
  end

  def can_view_action_logs?(target)
    target.present? && is_staff?
  end

  # Can we approve it?
  def can_approve?(target)
    is_staff? && target && target.active? && !target.approved?
  end

  def can_activate?(target)
    is_staff? && target && not(target.active?) && !Developer.configured_email?(target.email)
  end

  def can_suspend?(user)
    can_unsuspend?(user) && user.regular?
  end
  alias can_deactivate? can_suspend?

  def can_unsuspend?(user)
    user && is_staff? && (!user.staff? || is_admin?)
  end

  def can_revoke_admin?(admin)
    can_administer_user?(admin) && admin.admin?
  end

  def can_grant_admin?(user)
    can_administer_user?(user) && !user.admin?
  end

  def can_revoke_moderation?(moderator)
    can_administer?(moderator) && moderator.moderator?
  end

  def can_grant_moderation?(user)
    can_administer?(user) && !user.moderator?
  end

  def can_grant_bot_role?(bot, role, grants: nil)
    bot_role_target_eligible?(bot, role, grants:) && !bot.public_send("#{role}?")
  end

  def can_change_bot_role?(bot, role, grants: nil)
    return false if !bot_role_target?(bot, role)
    grants ||= bot.bot_role_grants.to_a
    bot_role_target_eligible?(bot, role, grants:) && bot.public_send("#{role}?") &&
      !grants.find { |grant| grant.role == role.to_s }.due?
  end

  def can_revoke_bot_role?(bot, role, grants: nil)
    bot_role_target?(bot, role) && bot.public_send("#{role}?") &&
      (grants || bot.bot_role_grants).any? { |grant| grant.role == role.to_s }
  end

  def can_manage_bot_roles?
    is_admin? && user.human? && user.active? && !user.suspended? && !user.anonymous? &&
      !user.is_impersonating && !bot_role_api_request? && !shared_session_request?
  end

  def can_view_bot_roles?(bot)
    is_admin? && bot&.bot? && !bot.is_system_user?
  end

  def bot_role_api_request?
    is_api? || request&.env&.dig(Auth::DefaultCurrentUserProvider::USER_API_KEY_ENV)
  end

  def shared_session_request?
    request&.env&.key?("HTTP_X_SHARED_SESSION_KEY")
  end

  def can_grant_title?(user, title = nil)
    return true if user && is_staff?
    return false if title.nil?
    return true if title.empty? # A title set to '(none)' in the UI is an empty string
    return false if user != @user

    if user
         .badges
         .where(allow_title: true)
         .pluck(:name)
         .any? { |name| Badge.display_name(name) == title }
      return true
    end

    user.groups.where(title: title).exists?
  end

  def can_use_primary_group?(user, group_id = nil)
    return false if !user || !group_id
    group = Group.find_by(id: group_id.to_i)
    return false if !is_me?(user) && !can_see_group_and_members?(group)

    user.group_ids.include?(group_id.to_i) && (group ? !group.automatic : false)
  end

  def can_use_flair_group?(user, group_id = nil)
    return false if !user || !group_id || !user.group_ids.include?(group_id.to_i)
    group = Group.find_by(id: group_id.to_i)
    return false if !is_me?(user) && !can_see_group_and_members?(group)
    group.present? && (group.flair_icon.present? || group.flair_upload_id.present?)
  end

  def can_change_primary_group?(user, group)
    user && can_edit_group?(group)
  end

  def can_change_trust_level?(user)
    user &&
      (is_admin? || (is_moderator? && SiteSetting.moderators_change_trust_levels && !user.staff?))
  end

  # Support sites that have to approve users
  def can_access_forum?
    return true unless SiteSetting.must_approve_users?
    return false if anonymous?

    # Staff can't lock themselves out of a site
    return true if is_staff?

    @user.approved?
  end

  def can_see_private_messages?(user_id)
    is_admin? || (authenticated? && @user.id == user_id)
  end

  def can_invite_group_to_private_message?(group, topic)
    can_see_topic?(topic) && can_send_private_message?(group)
  end

  ##
  # This should be used as a general, but not definitive, check for whether
  # the user can send private messages _generally_, which is mostly useful
  # for changing the UI.
  #
  # Please otherwise use can_send_private_message?(target, notify_moderators)
  # to check if a single target can be messaged.
  def can_send_private_messages?(notify_moderators: false)
    from_system = @user.is_system_user?
    from_bot = @user.bot?

    # User is authenticated
    authenticated? &&
      # User can send PMs, this can be covered by trust levels as well via AUTO_GROUPS
      (
        from_bot || from_system || notify_moderators ||
          @user.in_any_groups?(SiteSetting.personal_message_enabled_groups_map)
      )
  end

  ##
  # This should be used as a final check for when a user is sending a message
  # to a target user or group.
  def can_send_private_message?(target, notify_moderators: false, private_message_context: nil)
    target_is_user = target.is_a?(User)
    target_is_group = target.is_a?(Group)
    from_system = @user.is_system_user?

    # Must be a valid target
    return false if !(target_is_group || target_is_user)

    can_send_private_message =
      DiscoursePluginRegistry.apply_modifier(
        :guardian_can_send_private_message,
        target: target,
        user: @user,
      )
    return false if !can_send_private_message

    # Users can send messages to certain groups with the `everyone` messageable_level
    # even if they are not in personal_message_enabled_groups
    group_is_messageable = target_is_group && Group.messageable(@user).where(id: target.id).exists?

    plugin_can_send_private_message_to_target =
      authenticated? &&
        DiscoursePluginRegistry.apply_modifier(
          :guardian_can_send_private_message_to_target,
          false,
          guardian: self,
          target: target,
          private_message_context: private_message_context,
          notify_moderators: notify_moderators,
        )

    # User is authenticated and can send PMs, this can be covered by trust levels as well via AUTO_GROUPS
    (
      can_send_private_messages?(notify_moderators: notify_moderators) || group_is_messageable ||
        plugin_can_send_private_message_to_target
    ) &&
      # User disabled private message
      (is_staff? || target_is_group || target.user_option.allow_private_messages) &&
      # Can't send PMs to suspended users
      (is_staff? || target_is_group || !target.suspended?) &&
      # Check group messageable level
      (from_system || target_is_user || group_is_messageable || notify_moderators) &&
      # Silenced users can only send PM to staff
      (!is_silenced? || target.staff?)
  end

  def can_send_private_messages_to_email?
    # Staged users must be enabled to create a temporary user.
    return false if !SiteSetting.enable_staged_users
    # User is authenticated
    return false if !authenticated?
    # User is trusted enough
    @user.in_any_groups?(SiteSetting.personal_message_enabled_groups_map) &&
      @user.in_any_groups?(SiteSetting.send_email_messages_allowed_groups_map)
  end

  def can_export_entity?(entity, entity_id = nil, args = nil)
    return false if anonymous?
    return true if is_admin?
    return can_see_emails? && can_see_ip? if entity == "screened_email"
    return can_see_ip? if entity == "screened_ip"

    if is_moderator? && (entity != "user_archive" || entity_id.nil?)
      if entity == "report"
        report_name = args&.[](:name) || args&.[]("name")
        return true if report_name.blank?
        return !Report.hidden?(report_name, guardian: self)
      end
      return %w[staff_action screened_url report user_archive].include?(entity)
    end

    # Regular users can only export their archives
    return false unless entity == "user_archive"
    entity_id == @user.id || entity_id.nil?
  end

  def can_see_emails?
    return true if is_admin?
    SiteSetting.moderators_view_emails && is_moderator?
  end

  def can_see_ip?
    return true if is_admin?
    return true if is_moderator? && SiteSetting.moderators_view_ips

    false
  end

  def can_mute_user?(target_user)
    can_mute_users? && @user.id != target_user.id && !target_user.staff?
  end

  def can_mute_users?
    authenticated?
  end

  def can_ignore_user?(target_user)
    can_ignore_users? && @user.id != target_user.id && !target_user.staff?
  end

  def can_ignore_users?
    return false if anonymous?
    @user.staff? || @user.in_any_groups?(SiteSetting.ignore_allowed_groups_map)
  end

  def is_muting_user?(target_user)
    @user.muted_user_ids.include?(target_user.id)
  end

  def is_ignoring_user?(target_user)
    @user.ignored_user_ids.include?(target_user.id)
  end

  def is_muted_by_user?(target_user)
    target_user.muted_user_ids.include?(@user.id)
  end

  def is_ignored_by_user?(target_user)
    target_user.ignored_user_ids.include?(@user.id)
  end

  def allowed_theme_repo_import?(repo)
    return false if !@user.admin?

    allowed_repos = GlobalSetting.allowed_theme_repos
    if allowed_repos.present?
      urls = allowed_repos.split(",").map(&:strip)
      return urls.include?(repo)
    end

    true
  end

  def allow_themes?(theme_ids, include_preview: false)
    return true if theme_ids.blank?

    if allowed_theme_ids = Theme.allowed_remote_theme_ids
      return false if (theme_ids - allowed_theme_ids).present?
    end

    return true if include_preview && is_staff? && (theme_ids - Theme.theme_ids).blank?

    parent = theme_ids.first
    components = theme_ids[1..-1] || []

    Theme.user_theme_ids.include?(parent) && (components - Theme.components_for(parent)).empty?
  end

  def can_publish_page?(topic)
    return false if !SiteSetting.enable_page_publishing?
    return false if SiteSetting.secure_uploads?
    return false if topic.blank?
    return false if topic.private_message?
    return false unless can_see_topic?(topic)
    is_staff?
  end

  def can_see_about_stats?
    true
  end

  def can_see_site_contact_details?
    !SiteSetting.login_required? || authenticated?
  end

  def auth_token_id
    request&.env&.dig(Auth::DefaultCurrentUserProvider::USER_TOKEN_KEY)&.id
  end

  def current_login_id
    request&.env&.dig(Auth::DefaultCurrentUserProvider::BROWSER_LOGIN_ID)
  end

  def auth_token
    return if !request

    token = Auth::DefaultCurrentUserProvider.find_v0_auth_cookie(request).presence

    if !token
      cookie = Auth::DefaultCurrentUserProvider.find_v1_auth_cookie(request.env)
      token = cookie[:token] if cookie
    end

    UserAuthToken.hash_token(token) if token
  end

  def can_mention_here?
    return false if SiteSetting.here_mention.blank?
    return false if SiteSetting.max_here_mentioned < 1
    return false if !authenticated?
    return false if User.where(username_lower: SiteSetting.here_mention).exists?

    @user.in_any_groups?(SiteSetting.here_mention_allowed_groups_map)
  end

  def can_lazy_load_categories?
    in_any_groups?(SiteSetting.lazy_load_categories_groups_map)
  end

  def is_me?(other)
    other && authenticated? && other.is_a?(User) && @user == other
  end

  # Categories the user moderates through either the legacy moderation groups
  # or a `moderate` (or higher) category ACL grant.
  def category_group_moderator_scope
    return legacy_category_group_moderator_scope if !category_acl_moderation_allowed?

    legacy_scope =
      category_group_moderation_allowed? ? legacy_category_group_moderator_scope : Category.none
    acl_ids = category_acl_moderation_ids
    return legacy_scope if acl_ids.empty?

    Category.where(id: legacy_scope.select(:id)).or(Category.where(id: acl_ids))
  end

  # Only the ACL-granted part, honoring the ACL setting and anonymity; the
  # legacy moderation-group scope is deliberately left as it was. Grants whose
  # parent chain isn't reachable are dropped.
  def category_acl_moderation_ids
    return [] if !category_acl_moderation_allowed?

    @category_acl_moderation_ids ||= category_acl_reach.moderation_ids
  end

  # Scoped private-space management is an explicit, effective and reachable
  # manage_private_spaces grant. Staff, category edit rights and ownership do
  # not imply it.
  def can_manage_category_private_space?(category)
    return false if category.blank? || !category_acl_moderation_allowed?

    category_acl_reach.manage_private_space_ids.include?(category.id)
  end

  # Managing a category is not enough: a grant that doesn't propagate would leave
  # the creator without access to the new child.
  def can_create_private_subcategory?(category)
    return false if category.blank? || !category_acl_moderation_allowed?

    category_acl_reach.private_subcategory_parent_ids.include?(category.id)
  end

  def category_private_space_manage_ids
    return [] if !category_acl_moderation_allowed?

    category_acl_reach.manage_private_space_ids.to_a
  end

  def legacy_category_group_moderator_scope
    Category.joins(category_moderation_groups: { group: :group_users }).where(
      group_users: {
        user_id: user.id,
      },
    )
  end

  private

  def category_acl_reach
    @category_acl_reach ||= Acl::CategoryReach.new(user, readable_ids: base_secure_category_ids)
  end

  def category_group_moderator_ids
    ids = category_group_moderation_allowed? ? legacy_category_group_moderator_scope.pluck(:id) : []
    ids.to_set.merge(category_acl_moderation_ids)
  end

  def has_inherited_acl_permission?(model, id, permissions)
    cached = @inherited_acl_permissions&.dig(model, id)

    if cached
      return cached.intersect?(Array.wrap(permissions).map(&:to_s) | [Acl::Permissions::OWNER])
    end

    Acl::Inheritance.new(model, targets: model.where(id:)).target_ids(user, permissions).exists?
  end

  def bot_role_target?(bot, role)
    can_manage_bot_roles? && bot&.bot? && !bot.is_system_user? && BotRoleGrant.roles.key?(role)
  end

  def bot_role_target_eligible?(bot, role, grants:)
    bot_role_target?(bot, role) && BotRoleGrant.manages_all_staff_roles?(bot, grants:)
  end

  def is_my_own?(obj)
    return false if anonymous?
    return obj.user_id == @user.id if obj.respond_to?(:user_id) && obj.user_id && @user.id
    return obj.user == @user if obj.respond_to?(:user)

    false
  end

  def is_not_me?(other)
    @user.blank? || !is_me?(other)
  end

  def can_administer?(obj)
    is_admin? && obj.present? && obj.id&.positive?
  end

  def can_administer_user?(other_user)
    can_administer?(other_user) && is_not_me?(other_user)
  end

  def method_name_for(action, obj)
    method_name = :"can_#{action}_#{obj.class.name.underscore}?"
    method_name if respond_to?(method_name)
  end

  def can_do?(action, obj)
    if obj && authenticated?
      action_method = method_name_for action, obj
      (action_method ? public_send(action_method, obj) : true)
    else
      false
    end
  end

  def is_api?
    @user && request&.env&.dig(Auth::DefaultCurrentUserProvider::API_KEY_ENV)
  end

  protected

  def category_group_moderation_allowed?
    authenticated? && SiteSetting.enable_category_group_moderation
  end

  def category_acl_moderation_allowed?
    authenticated? && SiteSetting.enable_category_moderation_acl
  end

  def category_moderation_allowed?
    category_group_moderation_allowed? || category_acl_moderation_allowed?
  end
end
