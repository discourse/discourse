# frozen_string_literal: true

class AccessControlList::EvaluateModification
  include Service::Base

  params do
    attribute :new_acl, :array, default: -> { [] }
    attribute :target_id, :integer
    attribute :target_type, :string

    validates :target_type, presence: true
  end

  model :target_type_klass
  only_if(:evaluating_inherited_acl) do
    model :target
    policy :can_edit_acl
    model :proposed_local_acl, optional: true
    model :proposed_permissions, :fetch_inherited_permissions, optional: true
  end
  only_if(:evaluating_direct_acl) do
    model :proposed_permissions, :fetch_direct_permissions, optional: true
  end
  policy :user_will_not_lose_permission
  policy :user_will_have_permission

  private

  def fetch_target_type_klass(params:)
    Site.access_control_target_classes.find { |klass| klass.name == params.target_type }
  end

  def evaluating_inherited_acl(params:, target_type_klass:)
    params.target_id.present? && Acl::Inheritance.can_inherit_grants?(target_type_klass)
  end

  def fetch_target(params:, target_type_klass:)
    target_type_klass.find_by(id: params.target_id)
  end

  def can_edit_acl(guardian:, target:)
    target.acl_editable_by?(guardian)
  end

  def fetch_proposed_local_acl(guardian:, params:, target:, target_type_klass:)
    acl = Array(params.new_acl).reject { |entry| target_type_klass.acl_is_banned?(entry) }
    if !AccessControlList.with_permission(target, Acl::Permissions::OWNER).exists?
      acl << AccessControlList.flat_acl_for(guardian.user, Acl::Permissions::OWNER)
    end
    acl
  end

  def fetch_inherited_permissions(guardian:, target:, target_type_klass:, proposed_local_acl:)
    Acl::Inheritance
      .new(target_type_klass, targets: target_type_klass.where(id: target.id))
      .effective_permissions(guardian.user, local_acl: proposed_local_acl)
      .distinct
      .pluck(:permission)
  end

  def evaluating_direct_acl(params:, target_type_klass:)
    !evaluating_inherited_acl(params:, target_type_klass:)
  end

  def fetch_direct_permissions(guardian:, params:)
    acl = AccessControlList.inject_mandatory_acl(Array(params.new_acl), params.target_type)
    permissions =
      acl.filter_map do |entry|
        matches_user =
          if entry[:type].to_s == "group"
            guardian.user.in_any_groups?([entry[:id]])
          else
            entry[:id] == guardian.user.id
          end

        entry[:permission].to_s if matches_user
      end

    permissions << Acl::Permissions::OWNER if params.target_id.blank?
    permissions
  end

  def user_will_not_lose_permission(target_type_klass:, proposed_permissions:)
    !target_type_klass.has_loss_warning_permissions? ||
      proposed_permissions.include?(Acl::Permissions::OWNER) ||
      (target_type_klass.loss_warning_permissions - proposed_permissions).empty?
  end

  # Category ACLs are system-owned, so an admin edits them without any personal
  # grant and cannot be locked out by the draft.
  def user_will_have_permission(guardian:, target_type_klass:, proposed_permissions:)
    admin_editing_category_acl?(guardian, target_type_klass) || proposed_permissions.any?
  end

  def admin_editing_category_acl?(guardian, target_type_klass)
    guardian.authenticated? && guardian.is_admin? && target_type_klass == Category &&
      SiteSetting.enable_category_moderation_acl
  end
end
