# frozen_string_literal: true

# The groups a restricted parent grants that may be offered as the single
# access group of a delegated restricted child. Shared by the creation service
# and the UI capability so both agree; only groups the actor can see qualify.
module Categories
  module RestrictedChildAccessGroups
    PRIVACY_BREAKING_GROUP_IDS = [
      Group::AUTO_GROUPS[:everyone],
      Group::AUTO_GROUPS[:trust_level_0],
    ].freeze

    def self.selectable?(guardian, parent_category, group_id)
      return false if !parent_category.read_restricted
      return false if PRIVACY_BREAKING_GROUP_IDS.include?(group_id)

      group = Group.find_by(id: group_id)
      return false if group.blank? || !guardian.can_see_group?(group)

      parent_category.category_groups.exists?(group_id: group.id)
    end

    def self.for(guardian, parent_category)
      return [] if !parent_category.read_restricted

      parent_category
        .category_groups
        .where.not(group_id: PRIVACY_BREAKING_GROUP_IDS)
        .includes(:group)
        .map(&:group)
        .select { |group| guardian.can_see_group?(group) }
        .sort_by { |group| group.name.downcase }
    end
  end
end
