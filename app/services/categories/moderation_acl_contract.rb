# frozen_string_literal: true

module Categories
  class ModerationAclContract < Service::ContractBase
    attribute :acl_entries, :array do
      attribute :type, :symbol
      attribute :id, :integer
      attribute :permission, :string
      attribute :apply_to_children, :boolean, strict: true

      validate :permission_matches_mandatory_grant

      private

      def permission_matches_mandatory_grant
        grant = Category.conflicting_mandatory_grant(to_hash)
        return unless grant

        errors.add(
          :permission,
          I18n.t("categories.moderation_acl.mandatory_permission", permission: grant[:permission]),
        )
      end
    end

    validate :one_level_per_grantee, if: :acl_entries

    private

    def one_level_per_grantee
      grantees = acl_entries.map { |entry| [entry.type, entry.id] }
      errors.add(:acl_entries, :invalid) if grantees.uniq.size != grantees.size
    end
  end
end
