# frozen_string_literal: true

class AccessControlList < ActiveRecord::Base
  self.ignored_columns += %i[owner]
  # TODO(04-2027): Remove with the owner column.

  MAX_ENTRIES = 1000
  MAX_OWNERS = 100

  attr_accessor :allowed_groups_preloaded, :allowed_users_preloaded

  # NOTE: permission column is freeform, but some common
  # types are below. In the UI these would generally be
  # displayed as a role (e.g. adding -er), like Viewer,
  # Editor, Manager, Owner, etc:
  #
  # - view
  # - edit
  # - manage
  # - owner
  #
  # For categories for example we may have:
  #
  # - view
  # - manage
  # - create_post
  # - create_topic
  #
  # Generally the creator of whatever the linked target
  # record will become an owner by default.

  belongs_to :target, polymorphic: true

  validates :target_id, uniqueness: { scope: %i[target_type permission] }

  before_create { self.source = "core" if source.blank? }

  def allowed_users
    @allowed_users ||= User.where(id: allowed_user_ids).to_a
  end

  def allowed_groups
    if @allowed_groups_preloaded.present?
      @allowed_groups ||= @allowed_groups_preloaded
    else
      @allowed_groups ||= Group.where(id: allowed_group_ids).to_a
    end
  end

  def self.relation
    super.extending(AccessControlListRelationMethods)
  end

  scope :allowing_user,
        ->(user_id) { where("allowed_user_ids @> ARRAY[:user_id]::bigint[]", user_id:) }
  scope :allowing_any_user,
        ->(user_ids) { where("allowed_user_ids && ARRAY[:user_ids]::bigint[]", user_ids:) }
  scope :allowing_group,
        ->(group_id) { where("allowed_group_ids @> ARRAY[:group_id]::bigint[]", group_id:) }
  scope :allowing_any_group,
        ->(group_ids) { where("allowed_group_ids && ARRAY[:group_ids]::bigint[]", group_ids:) }
  scope :allowing_users_in_group,
        ->(group_id) do
          where(
            "allowed_user_ids && ARRAY(SELECT user_id FROM group_users WHERE group_id = :group_id)::bigint[]",
            group_id:,
          )
        end
  scope :allowing_anonymous_users, -> { allowing_group(Group::AUTO_GROUPS[:anonymous_users]) }
  scope :with_permission, ->(target, permission) { where(target:, permission:) }

  scope :matching_user,
        ->(user) do
          groups = allowing_any_group(AccessControlList.matching_group_ids(user))
          user ? allowing_user(user.id).or(groups) : groups
        end

  def self.matching_group_ids(user)
    if user
      ids = user.belonging_to_group_ids + [Group::AUTO_GROUPS[:logged_in_users]]
      ids.concat(Group::AUTO_GROUPS.values_at(:admins, :staff, :moderators)) if user.is_system_user?
    else
      ids = [Group::AUTO_GROUPS[:anonymous_users]]
    end

    # TODO (martin) Remove when granular_anonymous_and_logged_in_groups_permissions becomes permanent,
    # it's similar logic to User.in_any_groups?
    if !SiteSetting.granular_anonymous_and_logged_in_groups_permissions
      ids << Group::AUTO_GROUPS[:everyone]
    end
    ids.uniq
  end

  scope :matching_group,
        ->(group) { allowing_any_group([group.id]).or(allowing_users_in_group(group.id)) }

  def self.inject_mandatory_acl(flattened_acl, target)
    target_klass =
      if target.is_a?(String)
        target.safe_constantize
      else
        target.class
      end

    return flattened_acl if !target_klass.has_mandatory_acl?

    flattened_acl = dedup_flattened_list(flattened_acl)

    target_klass.mandatory_acl.each do |mandatory_acl|
      next if flattened_acl.any? { |acl| AclTarget.acl_matches?(acl, mandatory_acl) }
      flattened_acl << mandatory_acl
    end

    flattened_acl
  end

  # Convenience method to expand & insert a flattened ACL in the following format:
  #
  # [{ type: "group", id: 3, permission: "edit" }]
  #
  # Converting it to include the allowed_group_ids, allowed_user_ids,
  # source, and so on.
  def self.bulk_insert_flattened_acl!(flattened_acl, target, source)
    flattened_acl = dedup_flattened_list(flattened_acl)
    bulk_insert_list = expand_list_for_bulk_insert(flattened_acl, target, source)
    propagating_entries =
      flattened_acl.select do |entry|
        entry[:apply_to_children] == true && entry[:permission].to_s != Acl::Permissions::OWNER
      end
    return insert_all!(bulk_insert_list) if propagating_entries.empty?

    transaction do
      inserted = insert_all!(bulk_insert_list, returning: %w[permission id])
      acl_ids = inserted.rows.to_h
      AccessControlListPropagation.insert_all!(
        propagating_entries.map do |entry|
          {
            access_control_list_id: acl_ids.fetch(entry[:permission].to_s),
            grantee_type: entry[:type].to_s,
            grantee_id: entry[:id],
          }
        end,
      )
      inserted
    end
  end

  # Takes a list in this format, which is the same
  # format from flattened_list that will come from the UI:
  #
  # [{ type: "group", id: 3, permission: "edit" }]
  #
  # And converts into ACL records that can be inserted into the DB with
  # .insert_all, ending up in a format like so:
  #
  # [{ permission: "edit", allowed_group_ids: [3], target_type: "Category", target_id: 123, source: "core" }]
  #
  # The created_at and updated_at dates are automatically added
  # by AR when .insert_all! is used
  def self.expand_list_for_bulk_insert(list, target, source)
    list = dedup_flattened_list(list)

    permissions_expanded =
      list.each_with_object({}) do |entry, permissions|
        permissions[entry[:permission]] ||= {}
        permissions[entry[:permission]][:allowed_group_ids] ||= []
        permissions[entry[:permission]][:allowed_user_ids] ||= []

        if entry[:type].to_sym == :group
          permissions[entry[:permission]][:allowed_group_ids] << entry[:id]
        end

        if entry[:type].to_sym == :user
          permissions[entry[:permission]][:allowed_user_ids] << entry[:id]
        end
      end

    permissions_expanded.map do |permission_name, permission|
      {
        permission: permission_name,
        allowed_user_ids: permission[:allowed_user_ids],
        allowed_group_ids: permission[:allowed_group_ids],
        target_type: target.class.polymorphic_name,
        target_id: target.id,
        source: source,
      }
    end
  end

  # Takes a flattened_list in this format below and removes
  # any duplicate entries, where duplicates are defined as having the same
  # type, id, and permission.
  #
  # [{ type: "group", id: 3, permission: "edit" }, { type: "group", id: 3, permission: "edit" }]
  #
  # Would be deduplicated to:
  #
  # [{ type: "group", id: 3, permission: "edit" }]
  def self.dedup_flattened_list(flattened_acl)
    flattened_acl.uniq { |acl| [acl[:type].to_sym, acl[:id], acl[:permission].to_s] }
  end

  # Takes a Group or User model instance and a provided permission and
  # converts it to the minimum needed format for a flattened ACL list
  # item like so:
  #
  # { type: :group, id: 3, permission: "edit" }
  def self.flat_acl_for(group_or_user, permission, apply_to_children: nil)
    entry = { type: group_or_user.is_a?(Group) ? :group : :user, id: group_or_user.id, permission: }
    entry[:apply_to_children] = apply_to_children unless apply_to_children.nil?
    entry
  end

  module AccessControlListRelationMethods
    # Batch-loads the allowed users and groups for every ACL in the relation
    # using two queries total (one per table), then memoizes the records onto
    # each ACL so #allowed_users / #allowed_groups don't trigger N+1s. Returns
    # the (now loaded) relation so it stays chainable.
    def preload_allowed
      acls = to_a

      groups_by_id = Group.where(id: acls.flat_map(&:allowed_group_ids).uniq).index_by(&:id)
      users_by_id = User.where(id: acls.flat_map(&:allowed_user_ids).uniq).index_by(&:id)

      acls.each do |acl|
        acl.allowed_groups_preloaded ||= acl.allowed_group_ids.filter_map { |id| groups_by_id[id] }
        acl.allowed_users_preloaded ||= acl.allowed_user_ids.filter_map { |id| users_by_id[id] }
      end

      self
    end

    def build_acl_entry(access_control_list, target_klass, type, id, allowed_object, for_target)
      mandatory =
        access_control_list.permission != Acl::Permissions::OWNER &&
          target_klass.acl_is_mandatory?({ type:, id:, permission: access_control_list.permission })

      list_entry = {
        type:,
        id:,
        mandatory:,
        permission: access_control_list.permission,
        display_name: build_display_name(type, allowed_object),
      }

      if type == :user
        list_entry[:avatar_template] = allowed_object.avatar_template
        list_entry[:username] = allowed_object.username
      end

      list_entry[:metadata] = { auto_group: allowed_object.automatic? } if type == :group

      if for_target.present?
        list_entry[:target_id] = for_target.id
        list_entry[:target_type] = target_klass.polymorphic_name
      else
        list_entry[:target_id] = access_control_list.target_id
        list_entry[:target_type] = target_klass.polymorphic_name
      end

      list_entry
    end

    def build_display_name(type, allowed_object)
      if type == :group
        allowed_object.full_name.presence || allowed_object.name
      else
        allowed_object.display_name
      end
    end

    # Used to display a list of user/group -> permission mappings
    # in the UI, and also to construct the TargetAcl and UserAcl
    # objects used for permission checks in Ruby.
    #
    # Takes an ActiveRecord::Relation of AccessControlList records and returns
    # an array of hashes in this format:
    #
    # {
    #  type: :group/:user,
    #  id: 3,
    #  permission: "edit",
    #  display_name: "Group Name",
    #  target_id: 123, # only if for_target is not provided
    #  target_type: "Category" # only if for_target is not provided
    # }
    #
    # If for_target is provided, then mixed Relations of
    # AccessControlList records with different targets will NOT
    # be allowed, as this is intended to be used for constructing
    # the TargetAcl for a specific target record e.g. a Category.
    def flattened_list(for_target: nil, include_propagation: true)
      preload_allowed

      if for_target.present?
        raise Acl::MixedTargetError if map(&:target).uniq.length > 1
      end

      propagating_grants =
        if include_propagation
          AccessControlListPropagation
            .where(access_control_list_id: map(&:id))
            .pluck(:access_control_list_id, :grantee_type, :grantee_id)
            .to_set
        else
          Set.new
        end

      flattened_list = []
      each do |access_control_list|
        target_klass =
          if for_target
            for_target.class
          else
            constantized_target = access_control_list.target_type.safe_constantize

            if constantized_target.nil?
              Rails.logger.warn(
                "[ACL] Unknown target type (#{access_control_list.target_type}) for ACL (#{access_control_list.id}), maybe the plugin is gone or the class has been renamed? Skipping...",
              )
            end

            constantized_target
          end

        next if !target_klass.respond_to?(:acl_is_mandatory?)

        allowed_groups_by_id = access_control_list.allowed_groups_preloaded.index_by(&:id)
        allowed_users_by_id = access_control_list.allowed_users_preloaded.index_by(&:id)

        access_control_list.allowed_group_ids.each do |group_id|
          allowed_group = allowed_groups_by_id[group_id]

          next if allowed_group.nil?

          list_entry =
            build_acl_entry(
              access_control_list,
              target_klass,
              :group,
              group_id,
              allowed_group,
              for_target,
            )

          if propagating_grants.include?([access_control_list.id, "group", group_id])
            list_entry[:apply_to_children] = true
          end
          flattened_list << list_entry
        end

        access_control_list.allowed_user_ids.each do |user_id|
          allowed_user = allowed_users_by_id[user_id]

          next if allowed_user.nil?

          list_entry =
            build_acl_entry(
              access_control_list,
              target_klass,
              :user,
              user_id,
              allowed_user,
              for_target,
            )

          if propagating_grants.include?([access_control_list.id, "user", user_id])
            list_entry[:apply_to_children] = true
          end
          flattened_list << list_entry
        end
      end

      flattened_list
    end

    # Used to easily access permissions for a single target, e.g. a Category,
    # accessed via the permission_acl method on a Model that has ACLs.
    def target_acl(target, include_propagation: false)
      ::Acl::Target.new(flattened_list(for_target: target, include_propagation:))
    end

    # Used to easily access permissions for a single user,
    # accessed via the permission_acl method on User.
    def user_acl
      ::Acl::User.new(flattened_list(include_propagation: false))
    end
  end
end

# == Schema Information
#
# Table name: access_control_lists
#
#  id                :bigint           not null, primary key
#  allowed_group_ids :bigint           default([]), not null, is an Array
#  allowed_user_ids  :bigint           default([]), not null, is an Array
#  permission        :string(100)      not null
#  source            :string(100)      not null
#  target_type       :string(255)      not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  target_id         :bigint           not null
#
# Indexes
#
#  idx_access_control_lists_allowed_group_ids          (allowed_group_ids) USING gin
#  idx_access_control_lists_allowed_user_ids           (allowed_user_ids) USING gin
#  idx_on_target_type_target_id_permission_f472902150  (target_type,target_id,permission) UNIQUE
#
