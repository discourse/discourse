# frozen_string_literal: true

class GroupDirectoryQuery
  MAX_OFFSET = 9_223_372_036_854_775_807

  TYPE_FILTERS = {
    my:
      Proc.new do |groups, user|
        raise Discourse::NotFound unless user
        Group.member_of(groups, user)
      end,
    owner:
      Proc.new do |groups, user|
        raise Discourse::NotFound unless user
        Group.owner_of(groups, user)
      end,
    public: Proc.new { |groups| groups.where(public_admission: true, automatic: false) },
    close: Proc.new { |groups| groups.where(public_admission: false, automatic: false) },
    automatic: Proc.new { |groups| groups.where(automatic: true) },
    non_automatic: Proc.new { |groups| groups.where(automatic: false) },
  }.freeze

  Result = Data.define(:groups, :total, :type_filters, :order, :memberships)

  Member = Data.define(:user, :owner, :added_at)
  MemberPage = Data.define(:members, :total)
  RequestPage = Data.define(:requests, :total)

  def self.validate_offset!(offset, parameter: :offset)
    offset = Discourse::Utils.exact_integer(offset)
    raise Discourse::InvalidParameters.new(parameter) unless offset&.between?(0, MAX_OFFSET)
    offset
  end

  def self.find_visible(guardian, id: nil, name: nil)
    name = name.to_s.strip.presence
    return if id.present? == name.present?

    groups = Group.visible_groups(guardian.user)
    return groups.find_by(id:) if id

    groups.find_by("LOWER(groups.name) = ?", name.downcase)
  end

  def self.member_page(
    group,
    guardian:,
    offset:,
    limit:,
    filter: nil,
    order: "username",
    ascending: true
  )
    guardian.ensure_can_see_group_members!(group)
    offset = validate_offset!(offset)
    users = filter_users(group.listed_users.includes(:user_option, :user_stat), filter, guardian)
    direction = ascending ? "ASC" : "DESC"
    sort =
      case order
      when "last_posted_at", "last_seen_at"
        "(CASE WHEN #{guardian.can_see_profile_sql} THEN users.#{order} END) #{direction} NULLS LAST"
      when "added_at"
        "group_users.created_at #{direction}"
      else
        "users.username_lower #{direction}"
      end
    users = users.reorder(Arel.sql(sort), username_lower: direction.downcase.to_sym)
    total = users.count
    members =
      users
        .select("users.*, group_users.owner AS group_owner, group_users.created_at AS added_at")
        .offset(offset)
        .limit(limit)
        .map { |user| Member.new(user:, owner: user[:group_owner], added_at: user[:added_at]) }
    MemberPage.new(members:, total:)
  end

  def self.request_page(group, guardian:, offset:, limit:, filter: nil, ascending: true)
    guardian.ensure_can_edit!(group)
    offset = validate_offset!(offset)
    requests = group.group_requests.includes(:user)
    if filter.present?
      matching_users = filter_users(group.requesters, filter, guardian)
      requests = requests.where(user_id: matching_users.select("users.id"))
    end
    direction = ascending ? :asc : :desc
    requests = requests.order(created_at: direction, id: direction)
    RequestPage.new(requests: requests.offset(offset).limit(limit).to_a, total: requests.count)
  end

  def self.filter_users(users, filter, guardian)
    return users if filter.blank?

    filter = filter.split(",") if filter.include?(",")
    if guardian.is_admin?
      users.filter_by_username_or_email(filter)
    else
      users.filter_by_username(filter)
    end
  end
  private_class_method :filter_users

  def initialize(user:, guardian:, modifier_context:)
    @user = user
    @guardian = guardian
    @modifier_context = modifier_context
  end

  def call(username: nil, filter: nil, type: nil, order: nil, ascending: false, page: 0, limit: 36)
    unless SiteSetting.enable_group_directory? || user&.staff?
      raise Discourse::InvalidAccess.new(:enable_group_directory)
    end
    offset = self.class.validate_offset!(page * limit, parameter: :page)

    groups = Group.visible_groups(user)
    type_filters = TYPE_FILTERS.keys

    if username.present?
      target_user = User.find_by_username(username)
      raise Discourse::NotFound if target_user.blank?

      groups = TYPE_FILTERS[:my].call(groups.members_visible_groups(user), target_user)
      type_filters -= %i[my owner]
    end

    groups = Group.search_groups(filter, groups:) if filter.present?

    if !guardian.is_staff?
      groups =
        groups.where("groups.automatic IS FALSE OR groups.id = ?", Group::AUTO_GROUPS[:moderators])
      type_filters.delete(:automatic)
    end

    if type.present?
      type = type.to_sym
      callback = TYPE_FILTERS[type]
      raise Discourse::InvalidParameters.new(:type) if callback.blank?

      groups = callback.call(groups, user)
    end

    groups = DiscoursePluginRegistry.apply_modifier(:groups_index_query, groups, modifier_context)
    type_filters.delete(:non_automatic)
    type_filters -= %i[my owner] if user.blank?

    order = allowed_order(groups, order)
    groups = apply_order(groups, order, ascending)
    total = groups.count
    groups = groups.offset(offset).limit(limit).to_a
    if Group.preloaded_custom_field_names.present?
      Group.preload_custom_fields(groups, Group.preloaded_custom_field_names)
    end
    memberships = user ? GroupUser.where(group: groups, user:).index_by(&:group_id) : {}

    Result.new(groups:, total:, type_filters:, order:, memberships:)
  end

  private

  attr_reader :guardian, :modifier_context, :user

  def allowed_order(groups, requested_order)
    requested_order = %w[name user_count].delete(requested_order)
    return requested_order if requested_order != "user_count"

    member_visible_group_ids = Group.members_visible_groups(user).unscope(:order).select(:id)
    requested_order if !groups.unscope(:order).where.not(id: member_visible_group_ids).exists?
  end

  def apply_order(groups, order, ascending)
    return groups if order.blank?

    direction = ascending ? "ASC" : "DESC"
    sort =
      if order == "user_count"
        "groups.user_count #{direction}, groups.name ASC"
      else
        "groups.name #{direction}"
      end
    groups.reorder(sort)
  end
end
