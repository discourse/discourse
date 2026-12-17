# frozen_string_literal: true

module Categories
  # Replaces the moderation ACL (`moderate` / `manage_private_spaces` grants) of a
  # category. Admin-only. Ownership is never taken from the caller: the system user
  # is seeded as the sole owner on first write and cannot be changed.
  class UpdateModerationAcl
    include Service::Base

    SOURCE = "core"

    params do
      attribute :category_id, :integer
      attribute :acl_entries, :array, default: -> { [] } do
        attribute :type, :symbol
        attribute :id, :integer
        attribute :permission, :string
        attribute :apply_to_children, :boolean, strict: true
      end

      validates :category_id, presence: true
      validate :one_level_per_grantee

      private

      def one_level_per_grantee
        grantees = acl_entries.map { |entry| [entry.type, entry.id] }
        errors.add(:acl_entries, :invalid) if grantees.uniq.size != grantees.size
      end
    end

    model :category
    policy :can_assign_moderation_acl
    step :apply_acl

    private

    def fetch_category(params:)
      Category.find_by(id: params.category_id)
    end

    def can_assign_moderation_acl(guardian:)
      guardian.is_admin? && SiteSetting.enable_category_moderation_acl
    end

    def apply_acl(guardian:, category:, params:)
      AccessControlList::Apply.call(
        guardian:,
        params: {
          acl_target_type: category.class.name,
          acl_target_id: category.id,
          acl_entries: params.acl_entries.map { |entry| entry.attributes.symbolize_keys },
          source: SOURCE,
          initial_owner_user_id: Discourse::SYSTEM_USER_ID,
        },
      ) { on_failure { fail!(I18n.t("categories.moderation_acl.update_failed")) } }
    end
  end
end
