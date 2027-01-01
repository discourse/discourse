# frozen_string_literal: true

module Acl
  # Category-specific view of the moderation grants a user holds, limited to
  # the ones that are reachable. It does not resolve inheritance itself: the
  # shared Acl::Inheritance decides which grants apply, and this only drops
  # the ones whose parent chain the user could not walk down.
  #
  # A category can be visited when the user can ordinarily read it or holds an
  # effective moderation grant on it, and its parent can be visited too. Grants
  # never make an ancestor readable. Cycles and missing parents fail closed.
  class CategoryReach
    GRANTED_PERMISSIONS = [
      Category::ACL_PERMISSIONS.moderate,
      Category::ACL_PERMISSIONS.manage_private_spaces,
    ].freeze

    # readable_ids are the restricted categories the user ordinarily reads.
    def initialize(user, readable_ids:)
      @user = user
      @readable_ids = readable_ids
    end

    # Returns the ids of categories where the user holds a reachable moderation
    # grant. Ownership is not a moderation grant, so it is filtered out here.
    def moderation_ids
      ids_for(GRANTED_PERMISSIONS)
    end

    # Same reachability rules, limited to effective manage_private_spaces
    # grants. Moderation alone and ownership never qualify.
    def manage_private_space_ids
      ids_for([Category::ACL_PERMISSIONS.manage_private_spaces])
    end

    # Managed categories where the user would also manage a new child.
    def private_subcategory_parent_ids
      @private_subcategory_parent_ids ||=
        if manage_private_space_ids.empty?
          []
        else
          Acl::Inheritance
            .new(Category, targets: Category.where(id: manage_private_space_ids))
            .new_child_permissions(@user)
            .where(permission: Category::ACL_PERMISSIONS.manage_private_spaces)
            .distinct
            .pluck(:checked_target_id)
        end
    end

    private

    # Every grant lets the user visit its category, so the chain walk uses all
    # of them and only the result is limited to the requested permissions.
    def ids_for(permissions)
      @ids_for ||= {}
      @ids_for[permissions] ||= begin
        granted = grant_rows.map(&:first).to_set
        wanted = grant_rows.select { |_, permission| permissions.include?(permission) }.map(&:first)
        wanted.empty? ? [] : reachable(granted, wanted.uniq)
      end
    end

    # Shared by every permission set so one resolver runs the query only once.
    def grant_rows
      @grant_rows ||=
        Acl::Inheritance
          .new(Category)
          .effective_permissions(@user)
          .where(permission: GRANTED_PERMISSIONS)
          .distinct
          .pluck(:checked_target_id, :permission)
    end

    # Only the granted categories and their ancestors are needed to walk the
    # chains. UNION dedups on stable row columns, so cycles terminate.
    def granted_with_ancestors(granted)
      DB.query_array(<<~SQL, ids: granted.to_a)
        WITH RECURSIVE chain(id, parent_category_id, read_restricted) AS (
          SELECT id, parent_category_id, read_restricted
          FROM categories
          WHERE id IN (:ids)
          UNION
          SELECT c.id, c.parent_category_id, c.read_restricted
          FROM categories c
          JOIN chain ON c.id = chain.parent_category_id
        )
        SELECT id, parent_category_id, read_restricted FROM chain
      SQL
    end

    def reachable(granted, wanted)
      parents = {}
      public_ids = Set.new
      granted_with_ancestors(granted).each do |id, parent_id, restricted|
        parents[id] = parent_id
        public_ids << id if !restricted
      end
      readable = @readable_ids.to_set

      visitable = {}
      wanted.select do |id|
        chain = []
        current = id
        result = nil
        while result.nil?
          if visitable.key?(current)
            result = visitable[current]
          elsif !parents.key?(current) || chain.include?(current) ||
                !(
                  public_ids.include?(current) || readable.include?(current) ||
                    granted.include?(current)
                )
            result = false
          elsif parents[current].nil?
            chain << current
            result = true
          else
            chain << current
            current = parents[current]
          end
        end
        chain.each { |node| visitable[node] = result }
        visitable[id]
      end
    end
  end
end
