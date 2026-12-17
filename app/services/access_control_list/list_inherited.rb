# frozen_string_literal: true

class AccessControlList::ListInherited
  include Service::Base

  params do
    attribute :target_type, :string
    attribute :target_id, :string
    attribute :user_id, :string

    validates :target_type, :target_id, presence: true
  end

  model :target_class
  policy :target_can_inherit_grants
  model :target
  policy :can_edit_acl
  model :user, optional: true
  policy :requested_user_exists
  model :inherited_acl, optional: true

  private

  def fetch_target_class(params:)
    Site.access_control_target_classes.find { |klass| klass.name == params.target_type }
  end

  def target_can_inherit_grants(target_class:)
    Acl::Inheritance.can_inherit_grants?(target_class)
  end

  def fetch_target(params:, target_class:)
    target_class.find_by(id: params.target_id)
  end

  def can_edit_acl(guardian:, target:)
    target.acl_editable_by?(guardian)
  end

  def fetch_user(params:)
    User.find_by(id: params.user_id) if params.user_id
  end

  def requested_user_exists(params:, user:)
    params.user_id.nil? || user.present?
  end

  def fetch_inherited_acl(guardian:, target_class:, target:, user:)
    Acl::Inheritance.new(target_class, targets: target_class.where(id: target.id)).inherited_acl(
      guardian,
      user:,
    )
  end
end
