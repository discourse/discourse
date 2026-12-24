# frozen_string_literal: true

module Categories
  # Edit of the ordinary settings of a category by an actor whose only authority
  # is an effective, reachable `manage_private_spaces` grant (never staff and
  # never general category edit rights). It backs the normal category editor,
  # so everything is allowlisted: ACL, ownership, rosters, moves, category
  # types, custom and plugin fields, localizations, uploads, email-in, review
  # and moderation settings are all out of reach and rejected outright.
  #
  # Group permissions may change within the usual parent/child rules, with
  # these additions:
  # - the category stays as public or private as it was, and a private
  #   category cannot be opened to everyone, all members or trust level 0;
  # - groups the actor cannot see are never shown to them, so their existing
  #   permissions are carried over untouched;
  # - the actor and every category they managed keep their reach.
  class UpdateManagedCategory
    include Service::Base

    ATTRIBUTES = %i[
      name
      slug
      description
      color
      text_color
      style_type
      emoji
      icon
      topic_template
      topic_title_placeholder
      all_topics_wiki
      allow_unlimited_owner_edits_on_first_post
      default_slow_mode_seconds
      auto_close_hours
      auto_close_based_on_last_post
      allow_badges
      sort_order
      sort_ascending
      topic_featured_link_allowed
      show_subcategory_list
      num_featured_topics
      default_view
      subcategory_list_style
      default_top_period
      navigate_to_first_post_after_read
      search_priority
      read_only_banner
      default_list_filter
    ].freeze

    PRIVACY_BREAKING_GROUP_IDS = [
      *Categories::RestrictedChildAccessGroups::PRIVACY_BREAKING_GROUP_IDS,
      Group::AUTO_GROUPS[:logged_in_users],
    ].freeze

    params do
      attribute :category_id, :integer

      validates :category_id, presence: true
    end

    model :category
    policy :can_manage_category
    policy :attributes_allowed

    transaction do
      step :lock_category
      step :resolve_permissions
      step :snapshot
      policy :still_manages_category
      step :update_category
      policy :visibility_unchanged
      policy :reach_preserved
      step :log_update
    end

    private

    def fetch_category(params:)
      Category.find_by(id: params.category_id)
    end

    def can_manage_category(guardian:, category:)
      guardian.can_manage_category_settings?(category)
    end

    # `submitted_keys` are the keys the client really sent, so a field that is
    # not allowlisted fails the request instead of being silently dropped.
    def attributes_allowed(attributes:, submitted_keys:)
      allowed = [*ATTRIBUTES, :permissions]
      submitted_keys.present? && (submitted_keys - allowed).empty? &&
        (submitted_keys - [:permissions]).all? { |key| attributes.key?(key) }
    end

    # Hidden groups are carried over from what is saved now, so nobody may change
    # them between reading and writing.
    def lock_category(category:)
      category.lock!
    end

    # Fills context[:new_permissions] with the full replacement, or leaves it nil
    # when the request does not touch permissions.
    def resolve_permissions(guardian:, category:, submitted_keys:, requested_permissions:)
      return if !submitted_keys.include?(:permissions)

      submitted = submitted_group_permissions(requested_permissions)
      fail!(I18n.t("category.errors.invalid_permissions")) if submitted.nil?

      existing = category.category_groups.pluck(:group_id, :permission_type).to_h
      hidden = existing.slice(*existing.keys - visible_group_ids(guardian, existing.keys))
      permitted = visible_group_ids(guardian, submitted.keys)

      fail!(I18n.t("category.errors.invalid_permissions")) if (submitted.keys - permitted).present?

      added = submitted.keys - existing.keys
      if category.read_restricted && (added & PRIVACY_BREAKING_GROUP_IDS).present?
        fail!(I18n.t("category.errors.invalid_permissions"))
      end

      context[:new_permissions] = submitted.merge(hidden)
    end

    def snapshot(guardian:, category:)
      context[:was_restricted] = category.read_restricted
      context[:old_permissions] = category.permissions_params.presence ||
        { Group[:everyone].name => 1 }
      context[:reach_before] = manageable_ids(guardian.user)
    end

    # The role may have been removed while this save waited for the lock.
    def still_manages_category(category:)
      context[:reach_before].include?(category.id)
    end

    def update_category(category:, attributes:)
      if !CategoryUpdater.valid_description?(category, attributes[:description])
        fail!(category.errors.full_messages.to_sentence)
      end

      category.set_permissions(context[:new_permissions]) if context[:new_permissions]

      begin
        saved = category.update(attributes)
      rescue ArgumentError => error
        category.errors.add(:base, error.message)
        saved = false
      end
      fail!(category.errors.full_messages.to_sentence) if !saved
    end

    def visibility_unchanged(category:)
      Category.find(category.id).read_restricted == context[:was_restricted]
    end

    def reach_preserved(guardian:, category:)
      user = User.find(guardian.user.id)
      fresh = Category.find(category.id)

      (context[:reach_before] - manageable_ids(user)).empty? &&
        user.guardian.can_see_category?(fresh)
    end

    def log_update(guardian:, category:, attributes:)
      logged = attributes.to_h.with_indifferent_access
      logged[:permissions] = Category.find(category.id).permissions_params if context[
        :new_permissions
      ]

      StaffActionLogger.new(guardian.user).log_category_settings_change(
        category,
        logged,
        old_permissions: context[:old_permissions],
      )
    end

    def manageable_ids(user)
      Acl::CategoryReach.new(user, readable_ids: user.secure_category_ids).manage_private_space_ids
    end

    # Group id => permission type, or nil for anything malformed.
    def submitted_group_permissions(permissions)
      return if !permissions.is_a?(Hash)

      names = permissions.keys.map { |name| name.to_s.downcase }
      groups =
        Group.where("lower(name) IN (?)", names).to_a.index_by { |group| group.name.downcase }
      return if groups.size != names.uniq.size

      types = CategoryGroup.permission_types.values
      return if permissions.values.any? { |type| !type.is_a?(Integer) || types.exclude?(type) }

      permissions.to_h { |name, type| [groups[name.to_s.downcase].id, type] }
    end

    def visible_group_ids(guardian, group_ids)
      return [] if group_ids.empty?

      Group
        .visible_groups(guardian.user, nil, include_everyone: true, include_pseudogroups: true)
        .where(id: group_ids)
        .pluck(:id)
    end
  end
end
