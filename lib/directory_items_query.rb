# frozen_string_literal: true

class DirectoryItemsQuery
  PAGE_SIZE = 50
  PAGE_LIMIT = 10
  PERIODS = %w[daily weekly monthly quarterly yearly all].freeze

  Disabled = Class.new(StandardError)
  LoginRequired = Class.new(Discourse::InvalidAccess)
  InvalidPeriod = Class.new(StandardError)
  GroupNotFound = Class.new(StandardError)
  GroupAccessDenied = Class.new(Discourse::InvalidAccess)
  UserFieldNotFound = Class.new(StandardError)
  Result =
    Data.define(
      :items,
      :total,
      :last_updated_at,
      :period_type,
      :active_column_names,
      :page,
      :limit,
    ) do
      def next_page
        page + 1 if page < DirectoryItemsQuery::PAGE_LIMIT && (page + 1) * limit < total
      end
    end

  def initialize(user:, guardian:)
    @user = user
    @guardian = guardian
  end

  def list(period:, page: 0, limit: PAGE_SIZE, **filters)
    raise Disabled unless SiteSetting.enable_user_directory?
    if guardian.anonymous? && (SiteSetting.login_required || !guardian.public_can_see_profiles?)
      raise LoginRequired
    end
    raise InvalidPeriod if PERIODS.exclude?(period)

    page = Discourse::Utils.exact_integer(page)
    limit = Discourse::Utils.exact_integer(limit)
    unless page&.between?(0, PAGE_LIMIT) && limit&.between?(1, PAGE_SIZE)
      raise Discourse::InvalidParameters
    end

    call(period_type: DirectoryItem.period_types[period.to_sym], page:, limit:, **filters)
  end

  def call(
    period_type:,
    group_name: nil,
    exclude_group_names: nil,
    exclude_usernames: nil,
    order: nil,
    ascending: false,
    name: nil,
    username: nil,
    user_field_filters: nil,
    page: 0,
    limit: PAGE_SIZE,
    prioritize_user: false
  )
    items = DirectoryItem.where(period_type:).includes(user: %i[user_custom_fields primary_group])
    items = filter_group(items, group_name) if group_name.present?
    items, excluded_user_ids = exclude_groups(items, exclude_group_names)
    items = exclude_usernames(items, exclude_usernames)
    prioritize_user = false if user_field_filters.present?
    items = filter_name(items, name, prioritize_user:)
    items = filter_username(items, username)
    items = filter_user_fields(items, user_field_filters) if user_field_filters.present?
    items = order_items(items, order, ascending)
    items = items.includes(:user_stat) if period_type == DirectoryItem.period_types[:all]

    total = items.count
    page_items = items.limit(limit).offset(limit * page).to_a
    if prioritize_user
      prioritize_user!(page_items, period_type:, page:, group_name:, excluded_user_ids:)
    end

    Result.new(
      items: page_items,
      total:,
      last_updated_at: DirectoryItem.last_updated_at(period_type),
      period_type:,
      active_column_names: DirectoryColumn.active_column_names,
      page:,
      limit:,
    )
  end

  private

  attr_reader :guardian, :user

  def filter_group(items, group_name)
    group = Group.find_by(name: group_name)
    raise GroupNotFound if group.blank?

    guardian.ensure_can_see_group_and_members!(group)
    items.joins(user: :groups).where(groups: { id: group.id })
  rescue Discourse::InvalidAccess
    raise GroupAccessDenied
  end

  def exclude_groups(items, group_names)
    return items, [] if group_names.blank?

    group_ids =
      Group
        .where(name: group_names)
        .select { |group| guardian.can_see_group_and_members?(group) }
        .map(&:id)
    excluded_user_ids = GroupUser.where(group_id: group_ids).pluck(:user_id)
    [items.where.not(user_id: excluded_user_ids), excluded_user_ids]
  end

  def exclude_usernames(items, usernames)
    return items if usernames.blank?

    user_ids = User.where(username_lower: usernames.map(&:downcase)).select(:id)
    items.where.not(user_id: user_ids)
  end

  def filter_name(items, name, prioritize_user:)
    return items if name.blank?

    user_ids =
      UserSearch
        .new(
          name,
          include_staged_users: true,
          user_directory_search: true,
          limit: 200,
          search_custom_fields: true,
          searching_user: user,
        )
        .search
        .pluck(:id)
    return items.where("false") if user_ids.empty?

    user_ids << user.id if prioritize_user && user && items.where(user_id: user_ids).exists?
    items.where(user_id: user_ids)
  end

  def filter_username(items, username)
    return items if username.blank?

    user_id = User.where(username_lower: username.downcase).pick(:id)
    user_id ? items.where(user_id:) : items.where("false")
  end

  def filter_user_fields(items, filters)
    user_field_scope = guardian.is_staff? ? UserField.all : UserField.public_fields
    field_ids = filters.keys.map(&:to_i)
    allowed_field_ids = user_field_scope.where(id: field_ids).pluck(:id)
    raise UserFieldNotFound unless (field_ids - allowed_field_ids).empty?

    filters.each do |id, value|
      matching_users =
        UserCustomField.where(name: "#{User::USER_FIELD_PREFIX}#{id.to_i}", value:).select(:user_id)
      items = items.where(user_id: matching_users)
    end
    filter_visible_profiles(items)
  end

  # Only match users whose field values are visible to the viewer.
  def filter_visible_profiles(items)
    return items if guardian.is_staff?

    users = User.where(guardian.can_see_profile_sql)
    users = users.where.not(trust_level: TrustLevel[0]) if guardian.anonymous?
    items.where(user_id: users.select(:id))
  end

  def order_items(items, requested_order, ascending)
    default_order = DirectoryColumn.automatic_column_names.first
    order = requested_order.presence || default_order.to_s
    direction = ascending ? :asc : :desc

    if DirectoryColumn.active_column_names.include?(order.to_sym)
      items.order(order => direction, :id => :asc)
    elsif order == "username"
      items.joins(:user).order(users: { username: direction }, id: :asc)
    else
      order_by_user_field(items, order, direction, default_order)
    end
  end

  def order_by_user_field(items, order, direction, default_order)
    user_field_scope = guardian.is_staff? ? UserField.all : UserField.public_fields
    user_field = user_field_scope.find_by(name: order)
    if user_field.blank? || !guardian.public_can_see_profiles?
      return items.order(default_order => direction, :id => :asc)
    end

    field_name = "#{User::USER_FIELD_PREFIX}#{user_field.id}"
    visible = guardian.can_see_profile_sql
    visible = "(#{visible} AND users.trust_level > 0)" if guardian.anonymous?
    value_order =
      if user_field.number?
        value_sql = UserField.number_value_sql("user_custom_fields.value")
        Arel.sql("#{value_sql} #{direction.to_s.upcase} NULLS LAST")
      else
        { user_custom_fields: { value: direction } }
      end

    items
      .joins(:user)
      .joins(
        ActiveRecord::Base.sanitize_sql_array(
          [
            "LEFT OUTER JOIN user_custom_fields ON " \
              "user_custom_fields.user_id = directory_items.user_id AND " \
              "user_custom_fields.name = ? AND #{visible}",
            field_name,
          ],
        ),
      )
      .order(
        Arel.sql(
          "user_custom_fields.name = #{ActiveRecord::Base.connection.quote(field_name)} ASC",
        ),
      )
      .order(value_order)
      .order("directory_items.id ASC")
  end

  def prioritize_user!(items, period_type:, page:, group_name:, excluded_user_ids:)
    return if items.empty? || user.blank? || page != 0 || group_name.present?

    position = items.index { |item| item.user_id == user.id }
    return if (position || 10) < 10 || excluded_user_ids.include?(user.id)

    user_item =
      DirectoryItem
        .where(period_type:, user_id: user.id)
        .includes(:user_stat, user: %i[user_custom_fields primary_group])
        .first
    items.insert(0, user_item) if user_item
  end
end
