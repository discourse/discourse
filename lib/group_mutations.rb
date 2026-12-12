# frozen_string_literal: true

# Shared guards and user selection for the group mutation service objects, so
# HTTP controllers and the MCP server apply the same rules.
module GroupMutations
  class UnknownUsers < StandardError
    def initialize(values)
      super(I18n.t("groups.errors.users_not_found", values: values.join(", ")))
    end
  end

  class AutomaticGroup < StandardError
    def initialize(message = nil)
      super(message || I18n.t("groups.errors.can_not_modify_automatic"))
    end
  end

  InvalidSelectors = Class.new(StandardError)

  module_function

  def grants_privileges?(group)
    group.grant_trust_level.to_i.positive? || group.category_groups.exists? ||
      McpGroupScope.exists?(group_id: group.id) || grants_tag_permissions?(group)
  end

  def grants_tag_permissions?(group)
    TagGroupPermission
      .where(group_id: group.id)
      .where(<<~SQL, everyone: Group::AUTO_GROUPS[:everyone])
        NOT EXISTS (
          SELECT 1
          FROM tag_group_permissions public_permission
          WHERE public_permission.tag_group_id = tag_group_permissions.tag_group_id
            AND public_permission.group_id = :everyone
            AND public_permission.permission_type <= tag_group_permissions.permission_type
        )
      SQL
      .exists?
  end
  private_class_method :grants_tag_permissions?

  def require_tool_selectors!(usernames:, user_ids:, user_emails:, limit:)
    selectors = { usernames:, user_ids:, user_emails: }.compact_blank
    if selectors.size != 1
      raise InvalidSelectors, I18n.t("mcp.errors.group_member_selector_required")
    end
    if split_values(selectors.values.first).size > limit
      raise InvalidSelectors, I18n.t("mcp.errors.group_user_limit", count: limit)
    end

    selectors.merge(require_all: true)
  end

  def ensure_not_automatic!(group)
    raise AutomaticGroup if group.automatic
  end

  def resolve_users(
    guardian:,
    usernames: nil,
    user_id: nil,
    user_ids: nil,
    user_emails: nil,
    require_all: false
  )
    # Resolving an address reveals whether it has an account, so this follows the
    # staff-only rule core applies elsewhere via hide_email_address_taken.
    guardian.ensure_can_see_emails! if split_values(user_emails).present?

    if (values = split_values(usernames)).present?
      values = values.map { User.normalize_username(it) }
      found(
        User.where(username_lower: values),
        :username_lower,
        values,
        require_all:,
        error_key: :usernames,
      )
    elsif user_id.present?
      found(User.where(id: user_id.to_i), :id, [user_id.to_i], require_all:, error_key: :user_id)
    elsif (values = split_values(user_ids)).present?
      found(User.where(id: values), :id, values, require_all:, error_key: :user_ids)
    elsif (values = split_values(user_emails)).present?
      values = values.map { Email.downcase(it) }
      found(
        User.with_email(values),
        "user_emails.email",
        values,
        require_all:,
        error_key: :user_emails,
      )
    else
      User.none
    end
  end

  def split_values(value)
    Array.wrap(value).flat_map { it.to_s.split(",") }.map(&:strip).reject(&:blank?)
  end

  def found(users, column, values, require_all:, error_key:)
    if require_all
      missing = values.map(&:to_s) - users.pluck(column).map(&:to_s)
      raise UnknownUsers, missing if missing.present?
    elsif !users.exists?
      raise Discourse::InvalidParameters.new(error_key)
    end
    users
  end
  private_class_method :found
end
