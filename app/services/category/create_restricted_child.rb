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

  transaction do
    model :parent_category
    policy :can_manage_parent
    model :child_permissions, optional: true
    policy :access_group_selectable
    step :create_category
    policy :child_is_private
    policy :actor_can_oversee_child
    step :log_creation
  end

  private

  def fetch_parent_category(params:)
    Category.lock.find_by(id: params.parent_category_id)
  end

  def can_manage_parent(guardian:, parent_category:)
    guardian.can_manage_category_private_space?(parent_category)
  end

  def fetch_child_permissions(guardian:, parent_category:, params:)
    Categories::DelegatedGroupPermissions.new(guardian).for_child(
      parent_category,
      params.selected_group_id,
    )
  end

  def access_group_selectable(child_permissions:)
    !child_permissions.nil?
  end

  def create_category(guardian:, parent_category:, child_permissions:, params:)
    category =
      Category.new(
        name: params.name,
        description: params.description.presence,
        parent_category: parent_category,
        user: guardian.user,
      )
    category.set_permissions(child_permissions)
    fail!(category.errors.full_messages.to_sentence) if !category.save
    context[:category] = category
  end

  def child_is_private(category:)
    Categories::DelegatedGroupPermissions.private_child?(category)
  end

  def actor_can_oversee_child(guardian:, category:)
    fresh_guardian = User.find(guardian.user.id).guardian
    fresh_category = Category.find(category.id)
    fresh_guardian.can_manage_category_private_space?(fresh_category) &&
      fresh_guardian.can_see_category?(fresh_category)
  end

  def log_creation(guardian:, category:)
    StaffActionLogger.new(guardian.user).log_category_creation(category)
  end
end
