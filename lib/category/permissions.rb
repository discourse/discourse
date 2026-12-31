# frozen_string_literal: true

# Category access for one Guardian. Native posting rights are also used by actions
# such as invitations, where a manager's delegated participation doesn't suffice.
class Category::Permissions
  EMPTY_IDS = Set.new.freeze
  private_constant :EMPTY_IDS

  # Candidate users for background notifications. Inheritance and reach are checked per recipient.
  def self.moderation_candidates(category_id)
    grants =
      AccessControlList.where(
        target_type: "Category",
        target_id: Category.with_ancestors(category_id).select(:id),
        permission: Acl::CategoryReach::GRANTED_PERMISSIONS,
      )
    user_ids, group_ids = grants.pluck(:allowed_user_ids, :allowed_group_ids).transpose
    User
      .real
      .where(id: user_ids.to_a.flatten.uniq)
      .or(
        User.real.where(
          id: GroupUser.where(group_id: group_ids.to_a.flatten.uniq).select(:user_id),
        ),
      )
  end

  def initialize(guardian)
    @guardian = guardian
  end

  def readable?(category)
    return false unless category
    return true if @guardian.is_admin? && !SiteSetting.suppress_secured_categories_from_admin
    return true unless category.read_restricted
    if @guardian.is_staged? && category.email_in.present? && category.email_in_allow_strangers
      return true
    end

    readable_id?(category.id, read_restricted: true)
  end

  def readable_id?(id, read_restricted:)
    return true if read_restricted == false

    return true if (@native_secure_set ||= native_secure_ids.to_set).include?(id)

    acl_enabled? && (@acl_readable_set ||= acl_moderation_ids.to_set).include?(id)
  end

  def replyable?(category, ordinary: false)
    return false if !category || @guardian.is_anonymous?
    return true if @guardian.is_admin?

    natively_replyable_categories.exists?(id: category.id) ||
      (!ordinary && managed_ids.include?(category.id))
  end

  def native_secure_ids
    @native_secure_ids ||= @guardian.user&.secure_category_ids || []
  end

  def secure_ids
    @secure_ids ||= (native_secure_ids | acl_moderation_ids).sort
  end

  def readable_categories
    public_categories = Category.where(read_restricted: false)
    return public_categories unless @guardian.user

    categories =
      public_categories.or(
        Category.where(id: @guardian.user.ordinary_secure_categories.select(:id)),
      )
    ids = acl_moderation_ids
    categories = categories.or(Category.where(id: ids)) if ids.present?
    categories
  end

  def acl_moderation_ids
    acl_enabled? ? reach.moderation_ids : []
  end

  def managed_ids
    acl_enabled? ? (@managed_ids ||= reach.manage_private_space_ids.to_set) : EMPTY_IDS
  end

  def private_child_parent_ids
    if acl_enabled?
      (@private_child_parent_ids ||= reach.private_subcategory_parent_ids.to_set)
    else
      EMPTY_IDS
    end
  end

  def moderated_ids
    return EMPTY_IDS unless moderation_enabled?

    @moderated_ids ||=
      begin
        ids = legacy_moderation_enabled? ? legacy_moderated_categories.pluck(:id) : []
        ids.to_set.merge(acl_moderation_ids)
      end
  end

  def moderated_categories
    return Category.none unless moderation_enabled?

    native = legacy_moderation_enabled? ? legacy_moderated_categories : Category.none
    ids = acl_moderation_ids
    return native if ids.empty?

    Category.where(id: native.select(:id)).or(Category.where(id: ids))
  end

  def legacy_moderated_categories
    Category.joins(category_moderation_groups: { group: :group_users }).where(
      group_users: {
        user_id: @guardian.user&.id,
      },
    )
  end

  def legacy_moderation_enabled?
    @guardian.authenticated? && SiteSetting.enable_category_group_moderation
  end

  def acl_enabled?
    @guardian.authenticated? && SiteSetting.enable_category_moderation_acl
  end

  def moderation_enabled?
    legacy_moderation_enabled? || acl_enabled?
  end

  def replyable_categories(managers: true)
    native = CategoryGroup.categories_for(@guardian, Category::POST_CREATION_PERMISSIONS)
    managers ? including_managed_categories(native) : native
  end

  def natively_replyable_categories
    replyable_categories(managers: false)
  end

  def topic_creatable_categories(managers: true)
    scope = CategoryGroup.categories_for(@guardian, Category::TOPIC_CREATION_PERMISSIONS)
    scope = including_managed_categories(scope) if managers
    return scope if SiteSetting.allow_uncategorized_topics || @guardian.is_staff?

    scope.where.not(id: SiteSetting.uncategorized_category_id)
  end

  def including_managed_categories(categories)
    return categories if managed_ids.empty?

    categories.or(Category.where(id: managed_ids))
  end

  private

  def reach
    @reach ||= Acl::CategoryReach.new(@guardian.user, readable_ids: native_secure_ids)
  end
end
