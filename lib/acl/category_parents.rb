# frozen_string_literal: true

module Acl
  # Links each subcategory to its parent category so moderation grants that are
  # marked to apply to children flow down. Ownership is never inherited, and the
  # provider only applies while category moderation ACLs are enabled.
  class CategoryParents
    PERMISSIONS = {
      Category::ACL_PERMISSIONS.moderate => Category::ACL_PERMISSIONS.moderate,
      Category::ACL_PERMISSIONS.manage_private_spaces =>
        Category::ACL_PERMISSIONS.manage_private_spaces,
    }.freeze

    def self.enabled?
      SiteSetting.enable_category_moderation_acl
    end

    def self.child_model = Category

    def self.parent_model = Category

    def self.parent_pairs
      Category.unscoped.select(
        "categories.id AS child_id, categories.parent_category_id AS parent_id",
      )
    end
  end
end
