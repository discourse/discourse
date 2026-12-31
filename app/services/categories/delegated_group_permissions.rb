# frozen_string_literal: true

module Categories
  class DelegatedGroupPermissions
    BROAD_GROUP_IDS =
      Group::AUTO_GROUPS.values_at(:everyone, :logged_in_users, :trust_level_0).freeze

    def initialize(guardian)
      @guardian = guardian
    end

    def for_edit(category, permissions)
      return unless permissions.is_a?(Hash)

      types = CategoryGroup.permission_types.values
      return unless permissions.values.all? { |type| type.is_a?(Integer) && types.include?(type) }

      names = permissions.transform_keys { |name| name.to_s.downcase }
      eligible = editable_groups(category)
      visible = eligible.where("lower(groups.name) IN (?)", names.keys)
      submitted = visible.pluck(:id, :name).to_h { |id, name| [id, names.fetch(name.downcase)] }
      return unless submitted.size == names.size

      existing = category.category_groups.pluck(:group_id, :permission_type).to_h

      # The editor omits hidden groups. Keep their current grants under the category lock.
      hidden = existing.except(*eligible.where(id: existing.keys).pluck(:id))
      submitted.merge(hidden)
    end

    def editable_groups(category)
      groups = visible_groups
      return groups unless category.read_restricted?

      groups
        .where.not(id: BROAD_GROUP_IDS)
        .or(groups.where(id: category.category_groups.select(:group_id)))
    end

    def selectable_child_groups(parent)
      return Group.none unless parent.read_restricted

      visible_groups
        .joins(:category_groups)
        .where(category_groups: { category_id: parent.id })
        .where.not(id: BROAD_GROUP_IDS)
    end

    def for_child(parent, group_id)
      return {} unless group_id

      level =
        selectable_child_groups(parent).where(id: group_id).pick("category_groups.permission_type")
      { group_id => level } if level
    end

    def self.private_child?(category)
      broad =
        CategoryGroup.where(group_id: BROAD_GROUP_IDS + [Group::AUTO_GROUPS[:anonymous_users]])
      Category
        .where(id: category.id, read_restricted: true)
        .where.not(id: broad.select(:category_id))
        .exists?
    end

    private

    def visible_groups
      Group
        .visible_groups(
          @guardian.user,
          "groups.name ASC",
          include_everyone: true,
          include_pseudogroups: true,
        )
        .where.not(id: Group::AUTO_GROUPS[:anonymous_users])
    end
  end
end
