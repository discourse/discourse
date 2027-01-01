# frozen_string_literal: true

class CategoryGroup < ActiveRecord::Base
  belongs_to :category
  belongs_to :group

  delegate :name, to: :group, prefix: true

  def self.permission_types
    @permission_types ||= Enum.new(full: 1, create_post: 2, readonly: 3)
  end

  def self.categories_for(guardian, types)
    return Category.all if guardian.is_admin?
    if guardian.anonymous?
      return types.include?(:readonly) ? Category.where(read_restricted: false) : Category.none
    end

    Category.where(
      "(:staged AND LENGTH(COALESCE(email_in, '')) > 0 AND email_in_allow_strangers)
        OR (NOT categories.read_restricted
            AND categories.id NOT IN (SELECT category_id FROM category_groups))
        OR categories.id IN (
             SELECT category_id
             FROM category_groups
             WHERE permission_type IN (:permissions)
               AND (group_id IN (:public_groups)
                    OR group_id IN (SELECT group_id FROM group_users WHERE user_id = :user_id))
           )",
      staged: guardian.is_staged?,
      permissions: types.map { |type| CategoryGroup.permission_types[type] },
      user_id: guardian.user.id,
      public_groups: Group::AUTO_GROUPS.values_at(:everyone, :logged_in_users),
    )
  end
end

# == Schema Information
#
# Table name: category_groups
#
#  id              :integer          not null, primary key
#  permission_type :integer          default(1)
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  category_id     :integer          not null
#  group_id        :integer          not null
#
# Indexes
#
#  index_category_groups_on_group_id  (group_id)
#
