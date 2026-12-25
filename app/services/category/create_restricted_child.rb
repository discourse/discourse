# frozen_string_literal: true

# Delegated creation of an ordinary, restricted child category under a parent
# the actor manages through a scoped private-space grant. The child gets no
# ordinary members; the actor must reach it through the inherited grant, or the
# whole operation is rolled back.
#
# An optional access group may be selected, but only one the restricted parent
# already grants. It receives the parent's own permission level (never an
# upgrade), no group is copied, and no membership is touched. Public parents
# keep the empty behaviour and reject a selection.
class Category::CreateRestrictedChild
  include Service::Base

  PRIVACY_BREAKING_GROUP_IDS = Categories::RestrictedChildAccessGroups::PRIVACY_BREAKING_GROUP_IDS
  PG_INTEGER_MAX = 2_147_483_647

  params do
    attribute :parent_category_id, :integer
    attribute :name, :string
    attribute :description, :string
    # Kept as a string so malformed input is rejected instead of being
    # silently truncated by integer casting.
    attribute :access_group_id, :string

    validates :parent_category_id, :name, presence: true
    validates :description, length: { maximum: CategoryCreator::MAX_DESCRIPTION_LENGTH }
    validate :access_group_id_is_positive_integer

    def selected_group_id
      access_group_id.presence&.to_i
    end

    private

    def access_group_id_is_positive_integer
      return if access_group_id.nil? || access_group_id.empty?
      return if access_group_id.match?(/\A[1-9]\d{0,9}\z/) && access_group_id.to_i <= PG_INTEGER_MAX
      errors.add(:access_group_id, :invalid)
    end
  end

  model :parent_category
  policy :can_manage_parent
  policy :access_group_selectable

  transaction do
    step :create_category
    policy :child_is_private
    policy :actor_can_oversee_child
    step :log_creation
  end

  private

  def fetch_parent_category(params:)
    Category.find_by(id: params.parent_category_id)
  end

  def can_manage_parent(guardian:, parent_category:)
    guardian.can_manage_category_private_space?(parent_category)
  end

  def access_group_selectable(guardian:, parent_category:, params:)
    return true if params.selected_group_id.nil?
    Categories::RestrictedChildAccessGroups.selectable?(
      guardian,
      parent_category,
      params.selected_group_id,
    )
  end

  def parent_permission_type(parent_category, group_id)
    parent_category.category_groups.find_by(group_id:)&.permission_type
  end

  def create_category(guardian:, parent_category:, params:)
    category =
      Category.new(
        name: params.name,
        description: params.description.presence,
        parent_category: parent_category,
        user: guardian.user,
      )
    category.set_permissions(child_permissions(parent_category, params.selected_group_id))
    # Published only once the outermost transaction commits, so a rollback
    # never announces the category.
    category.skip_publish = true
    fail!(category.errors.full_messages.to_sentence) if !category.save
    DB.after_commit { Category.find_by(id: category.id)&.publish_category }
    context[:category] = category
  end

  def child_permissions(parent_category, access_group_id)
    return {} if access_group_id.nil?
    { access_group_id => parent_permission_type(parent_category, access_group_id) }
  end

  def child_is_private(category:)
    fresh = Category.find(category.id)
    fresh.read_restricted && fresh.category_groups.where(group_id: PRIVACY_BREAKING_GROUP_IDS).none?
  end

  def actor_can_oversee_child(guardian:, category:)
    fresh_guardian = Guardian.new(User.find(guardian.user.id))
    fresh_category = Category.find(category.id)
    fresh_guardian.can_manage_category_private_space?(fresh_category) &&
      fresh_guardian.can_see_category?(fresh_category)
  end

  def log_creation(guardian:, category:)
    StaffActionLogger.new(guardian.user).log_category_creation(category)
  end
end
