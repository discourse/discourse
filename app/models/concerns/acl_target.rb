# frozen_string_literal: true

module AclTarget
  extend ActiveSupport::Concern

  def self.acl_matches?(acl_a, acl_b)
    acl_a[:type].to_sym == acl_b[:type].to_sym && acl_a[:id] == acl_b[:id] &&
      acl_a[:permission].to_s == acl_b[:permission].to_s
  end

  def self.target_classes
    loaded_target_classes
  end

  def self.loaded_target_classes
    @loaded_target_classes ||= []
  end

  included do
    AclTarget.loaded_target_classes << self if !AclTarget.loaded_target_classes.include?(self)

    has_many :access_control_lists,
             as: :target,
             class_name: "AccessControlList",
             dependent: :destroy

    after_destroy :remove_access_control_policy

    scope :with_acl_permission,
          ->(guardian, permission) { with_any_acl_permissions(guardian, [permission]) }

    scope :with_any_acl_permissions,
          ->(guardian, permissions) do
            if Acl::Inheritance.can_inherit_grants?(klass)
              where(
                id:
                  Acl::Inheritance.new(klass, targets: unscope(:order, :limit, :offset)).target_ids(
                    guardian.user,
                    permissions,
                  ),
              )
            else
              where(
                id:
                  AccessControlList
                    .matching_user(guardian.user)
                    .where(
                      target_type: polymorphic_name,
                      permission: (Array.wrap(permissions) + [Acl::Permissions::OWNER]).uniq,
                    )
                    .select(:target_id),
              )
            end
          end

    def reload(options = nil)
      @permission_acl = nil
      super
    end
  end

  def permission_acl
    @permission_acl ||= AccessControlList.where(target: self).target_acl(self)
  end

  def acl_editable_by?(guardian)
    guardian.can_manage_acl_owner?(self)
  end

  class_methods do
    def acl_target_key
      name
    end

    def has_mandatory_acl?
      defined?(mandatory_acl).present? && mandatory_acl.length.positive?
    end

    def acl_is_mandatory?(acl)
      has_mandatory_acl? &&
        mandatory_acl.any? { |mandatory_acl| AclTarget.acl_matches?(acl, mandatory_acl) }
    end

    def has_banned_acl?
      defined?(banned_acl).present? && banned_acl.length.positive?
    end

    def acl_is_banned?(acl)
      has_banned_acl? && banned_acl.any? { |banned_acl| AclTarget.acl_matches?(acl, banned_acl) }
    end

    def has_loss_warning_permissions?
      defined?(loss_warning_permissions).present? && loss_warning_permissions.length.positive?
    end

    def acl_triggers_loss_warning?(acl)
      has_loss_warning_permissions? &&
        loss_warning_permissions.any? { |permission| acl[:permission].to_s == permission.to_s }
    end
  end

  private

  def remove_access_control_policy
    AccessControlPolicy.where(target: self).delete_all
  end
end
