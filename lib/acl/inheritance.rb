# frozen_string_literal: true

module Acl
  # Work out which grants apply to the targets we're checking. A grant can
  # come from the target's own ACL or from a parent farther up the chain.
  #
  # Give this a scope of targets to check. We use the same lookup to check one
  # target in Guardian, filter a list in SQL, preview a change, or show the source
  # of an inherited grant in the editor.
  class Inheritance
    def self.can_inherit_grants?(model)
      return false if !model.respond_to?(:polymorphic_name)

      providers.any? { |provider| provider.child_model.polymorphic_name == model.polymorphic_name }
    end

    def self.can_propagate_grants?(model)
      providers.any? { |provider| provider.parent_model.polymorphic_name == model.polymorphic_name }
    end

    # Get the enabled providers. Each returns at most one row per child, with
    # child_id and parent_id aliases, plus a map of the permissions it passes down.
    def self.providers
      core_providers.select(&:enabled?) + DiscoursePluginRegistry.acl_parent_providers
    end

    def self.core_providers
      [CategoryParents]
    end

    def initialize(model, targets: model.all)
      @model = model
      @targets = targets
    end

    # Return a subquery of checked target IDs that grant any of these permissions.
    # Check the permissions after resolving overrides.
    #
    # If a child role replaces a parent's role, we only check what the child role grants.
    # Explicit owners qualify for every permission on the target they own.
    def target_ids(user, permissions)
      effective_permissions(user)
        .where(permission: Array.wrap(permissions).map(&:to_s) | [Permissions::OWNER])
        .select(:checked_target_id)
        .distinct
    end

    # Return the grants that apply to this user. Pass a draft ACL to preview a save.
    def effective_permissions(user, local_acl: nil)
      assignments(user:, local_acl:)
    end

    # Return the grants this user would have on a new child of each target. A new child
    # has no ACL of its own, so only propagating and mandatory grants count.
    #
    # Assumes children use the same permission names as the target.
    def new_child_permissions(user)
      assignments(user:, new_child: true)
    end

    # Build the editor rows with the grantee and the ancestor that granted access.
    # Pass a user to show what they inherit, including grants from their groups.
    def inherited_acl(guardian, user: nil)
      sources =
        assignments(user:, inherited_only: true).order(
          :depth,
          :grantee_type,
          :grantee_id,
          :permission,
        ).pluck(
          :target_type,
          :target_id,
          :source_permission,
          :grantee_type,
          :grantee_id,
          :permission,
        )
      return [] if sources.empty?

      # Only show where a grant came from if the editor can see that target.
      targets =
        sources
          .group_by(&:first)
          .flat_map do |type, rows|
            type
              .constantize
              .where(id: rows.map { |row| row[1] })
              .select { |target| guardian.can_see?(target) }
          end
      targets_by_key = targets.index_by { |target| [target.class.polymorphic_name, target.id] }
      source_urls =
        targets_by_key.transform_values do |target|
          if target.is_a?(Category) && guardian.can_edit_category?(target)
            "#{target.slug_url_without_id}/edit/security"
          end
        end
      acls = AccessControlList.where(target: targets)
      entries =
        acls
          .flattened_list(include_propagation: false)
          .index_by do |entry|
            [
              entry[:target_type],
              entry[:target_id],
              entry[:permission],
              entry[:type].to_s,
              entry[:id],
            ]
          end
      groups = acls.flat_map(&:allowed_groups_preloaded).index_by(&:id)

      sources.filter_map do |type, id, source_permission, grantee_type, grantee_id, permission|
        entry = entries[[type, id, source_permission, grantee_type, grantee_id]]
        next if !entry

        target = targets_by_key.fetch([type, id])
        entry.merge(
          permission:,
          mandatory: false,
          group_name: (groups[grantee_id]&.name if grantee_type == "group"),
          inherited_from: target.try(:name) || target.try(:title) || type,
          inherited_from_url: source_urls[[type, id]],
        )
      end
    end

    private

    # Build the shared lookup. Pass a draft local_acl to replace the saved local
    # grants for a preview. Mandatory grants still apply with an empty draft.
    # The editor uses inherited_only to get ancestor grants for display.
    # Use new_child to require propagation from the target's own grants too.
    def assignments(user: nil, local_acl: nil, inherited_only: false, new_child: false)
      checked_targets = @targets.reselect(@model.arel_table[:id]).to_sql
      model_type = quote(@model.polymorphic_name)
      identity_map = (@model::ACL_PERMISSIONS.values - [Permissions::OWNER]).index_with(&:itself)
      filter_grantees = !inherited_only || user.present?
      group_ids = AccessControlList.matching_group_ids(user) if filter_grantees
      mandatory = []
      if !inherited_only && @model.has_mandatory_acl?
        mandatory =
          @model.mandatory_acl.select do |entry|
            entry[:type].to_s == "user" ? entry[:id] == user&.id : group_ids.include?(entry[:id])
          end
      end

      # Start at each target and walk up its parent chain, keeping track of
      # how permissions translate as we go. Collect grants from the target
      # and from ancestors where the grant is set to propagate. Ownership stays local.
      #
      # Keep the closest grants for each user or group. When checking a user,
      # their closest direct grant also overrides group grants farther up.
      # Group grants at the same level still apply.
      #
      #   Parent   Editors can edit
      #     |
      #   Child    John can view
      #
      # John gets view on the child. The other Editors still get edit from the parent.
      sql = <<~SQL
        WITH RECURSIVE ancestors AS (
          SELECT id::bigint AS checked_target_id, #{model_type}::text AS target_type,
                 id::bigint AS target_id, 0 AS depth, #{quote(identity_map.to_json)}::jsonb AS permission_map,
                 ARRAY[#{model_type} || ':' || id] AS path
          FROM (#{checked_targets}) AS checked_targets
          #{require_stored_grants(user, filter_grantees) if local_acl.nil? && mandatory.empty?}
          UNION ALL
          SELECT ancestors.checked_target_id, parent.target_type, parent.target_id, ancestors.depth + 1,
                 CASE
                   WHEN parent.identity_permissions AND parent.permissions = ancestors.permission_map
                     THEN ancestors.permission_map
                   ELSE COALESCE((
                     SELECT jsonb_object_agg(mapping.key, parent.permissions -> mapping.value)
                     FROM jsonb_each_text(ancestors.permission_map) AS mapping
                     WHERE parent.permissions ? mapping.value
                   ), '{}'::jsonb)
                 END,
                 ancestors.path || (parent.target_type || ':' || parent.target_id)
          FROM ancestors
          JOIN (#{parent_candidates}) AS parent
            ON parent.child_type = ancestors.target_type AND parent.child_id = ancestors.target_id
          WHERE NOT (parent.target_type || ':' || parent.target_id = ANY(ancestors.path))
        ),
        candidate_grants AS (
          SELECT ancestors.checked_target_id, ancestors.depth, ancestors.target_type, ancestors.target_id,
                 CASE WHEN ancestors.depth = 0 THEN acl.permission ELSE mapped.key END AS permission,
                 acl.permission::text AS source_permission, grantee.*
          FROM ancestors
          JOIN access_control_lists AS acl
            ON acl.target_type = ancestors.target_type AND acl.target_id = ancestors.target_id
          CROSS JOIN LATERAL (
            SELECT 'user'::text AS grantee_type, unnest(acl.allowed_user_ids) AS grantee_id
            UNION ALL
            SELECT 'group'::text, unnest(acl.allowed_group_ids)
            WHERE acl.permission <> 'owner'
          ) AS grantee
          LEFT JOIN LATERAL jsonb_each_text(ancestors.permission_map) AS mapped
            ON mapped.value = acl.permission
          WHERE (#{"ancestors.depth = 0 OR " if !new_child}(acl.permission <> 'owner' AND EXISTS (
            SELECT 1
            FROM access_control_list_propagations AS propagation
            WHERE propagation.access_control_list_id = acl.id
              AND propagation.grantee_type = grantee.grantee_type
              AND propagation.grantee_id = grantee.grantee_id
          )))
            #{"AND ancestors.depth > 0" if inherited_only || !local_acl.nil?}
          #{local_grants(Array(local_acl) + mandatory, model_type) unless inherited_only}
        ),
        ranked AS (
          SELECT candidate_grants.*,
                 min(depth) OVER (PARTITION BY checked_target_id, grantee_type, grantee_id) AS grantee_depth,
                 min(depth) FILTER (WHERE grantee_type = 'user') OVER (PARTITION BY checked_target_id) AS user_depth
          FROM candidate_grants
          #{matching_grantee_filter(user, group_ids) if filter_grantees}
        )
        SELECT checked_target_id, depth, target_type, target_id, permission, source_permission, grantee_type, grantee_id
        FROM ranked
        WHERE depth = grantee_depth
          #{"AND (user_depth IS NULL OR depth <= user_depth)" if filter_grantees}
          AND permission IS NOT NULL
          #{banned_grant_filter}
      SQL

      # Return a relation so a caller can filter for a permission or check for
      # a match without loading every grant into Ruby.
      AccessControlList.unscoped.from(Arel.sql("(#{sql}) AS \"#{AccessControlList.table_name}\""))
    end

    # Keep direct grants to the current user and grants to groups they belong to.
    # For an anonymous check, we only have the groups that apply to guests.
    def matching_grantee_filter(user, group_ids)
      AccessControlList.sanitize_sql_array([<<~SQL, { user_id: user&.id, group_ids: }])
            WHERE (grantee_type = 'user' AND grantee_id = :user_id)
               OR (grantee_type = 'group' AND grantee_id IN (:group_ids))
          SQL
    end

    # We can skip walking the tree if no stored grants could apply and we have
    # no draft or mandatory grants to add to the query.
    def require_stored_grants(user, filter_grantees)
      types = [@model, *self.class.providers.map(&:parent_model)].map(&:polymorphic_name).uniq
      grants = AccessControlList.where(target_type: types)
      grants = grants.matching_user(user) if filter_grantees
      "WHERE EXISTS (#{grants.select(1).to_sql})"
    end

    # Combine the links from each provider. If two providers give us a link for
    # the same child, skip it so we don't guess which parent grants access.
    def parent_candidates
      self
        .class
        .providers
        .group_by { |provider| provider.child_model.polymorphic_name }
        .map do |child_type, providers|
          edges =
            providers.map { |provider| parent_edges(child_type, provider) }.join(" UNION ALL ")
          if providers.one?
            edges
          else
            <<~SQL
            SELECT child_type, child_id, target_type, target_id, permissions, identity_permissions
            FROM (
              SELECT candidates.*, count(*) OVER (PARTITION BY child_id) AS parent_count
              FROM (#{edges}) AS candidates
            ) AS counted
            WHERE parent_count = 1
          SQL
          end
        end
        .join(" UNION ALL ")
    end

    # Put each provider's links in the same shape so the walk can move between
    # model types. The map keys are child permissions and the values are parent
    # permissions. An identity map keeps the same permission names.
    def parent_edges(child_type, provider)
      permissions =
        provider::PERMISSIONS.stringify_keys.transform_values(&:to_s).except(Permissions::OWNER)
      identity = permissions.all? { |child, parent| child == parent }
      <<~SQL
        SELECT #{quote(child_type)}::text AS child_type, pairs.child_id,
               #{quote(provider.parent_model.polymorphic_name)}::text AS target_type,
               pairs.parent_id::bigint AS target_id,
               #{quote(permissions.to_json)}::jsonb AS permissions,
               #{quote(identity)} AS identity_permissions
        FROM (#{provider.parent_pairs.to_sql}) AS pairs
        WHERE pairs.parent_id IS NOT NULL
      SQL
    end

    # Add draft and mandatory grants at depth zero so they count as local grants.
    def local_grants(entries, model_type)
      return if entries.empty?

      <<~SQL
        UNION ALL
        SELECT checked_targets.id::bigint, 0, #{model_type}::text, checked_targets.id::bigint,
               entries.permission, entries.permission, entries.grantee_type, entries.grantee_id
        FROM (#{@targets.reselect(@model.arel_table[:id]).to_sql}) AS checked_targets
        CROSS JOIN (VALUES #{grant_values(entries)}) AS entries(permission, grantee_type, grantee_id)
      SQL
    end

    # Drop the combinations of grantee and permission the checked model bans.
    def banned_grant_filter
      return if !@model.has_banned_acl?

      <<~SQL
        AND (permission, grantee_type, grantee_id) NOT IN (VALUES #{grant_values(@model.banned_acl)})
      SQL
    end

    # Turn each flattened grant into a quoted SQL VALUES row.
    def grant_values(entries)
      entries
        .map do |entry|
          "(#{quote(entry[:permission].to_s)}::text, #{quote(entry[:type].to_s)}::text, #{quote(entry[:id].to_i)}::bigint)"
        end
        .join(", ")
    end

    # Quote interpolated values using the target model's database connection.
    def quote(value)
      @model.connection.quote(value)
    end
  end
end
