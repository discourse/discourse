# frozen_string_literal: true

module DiscoursePolicy
  class PostPolicySync
    RENEW_DAYS_RANGE = 1..2_147_483_647
    RENEW_START_YEARS = 1..9999

    def self.call(post:, previous_raw:)
      new(post).call(previous_raw)
    end

    def self.reconcile(doc:, post:)
      new(post).reconcile(doc)
    end

    def initialize(post)
      @post = post
    end

    def reconcile(doc)
      policy_node = PolicyMarkup.policy_nodes(doc).first
      return clear_policy if !eligible_post? || policy_node.blank? || post.post_policy.blank?

      sync_policy_node_attributes(policy_node:, post_policy: post.post_policy)
    end

    def call(previous_raw)
      return clear_policy unless eligible_post?
      return if PolicyMarkup.quotes_others?(post.raw)

      editor = post.acting_user
      return if !allowed_user?(editor)

      policy_node = PolicyMarkup.submitted_policies(post.raw).first
      return clear_policy if policy_node.blank?

      previous_policies = PolicyMarkup.submitted_policies(previous_raw).map(&:to_html)
      return if policy_node.to_html == previous_policies.first
      return clear_policy if previous_policies.include?(policy_node.to_html)

      existing_policy = post.post_policy

      new_group_ids = extract_group_ids(policy_node)
      return clear_policy if new_group_ids.empty?

      existing_ids = existing_policy ? existing_policy.post_policy_groups.pluck(:group_id) : []
      add_to_group = find_target_group(policy_node)
      author_can_manage_target = can_manage_group?(post.user, add_to_group)
      editor_can_manage_target =
        editor == post.user ? author_can_manage_target : can_manage_group?(editor, add_to_group)
      desired_add_users_to_group = author_can_manage_target ? add_to_group.id : nil
      grant_changed =
        existing_policy.nil? || desired_add_users_to_group != existing_policy.add_users_to_group ||
          new_group_ids.sort != existing_ids.sort

      return if grant_changed && author_can_manage_target && !editor_can_manage_target

      post_policy = existing_policy || post.build_post_policy
      new_relations = build_group_relations(post_policy:, new_group_ids:, existing_ids:)
      apply_renew(post_policy:, policy_node:)
      group_removal = apply_version(post_policy:, policy_node:, editor:)
      apply_reminder(post_policy:, policy_node:)
      post_policy.private = policy_node["data-private"] == "true"
      post_policy.add_users_to_group =
        if author_can_manage_target && (!grant_changed || editor_can_manage_target)
          add_to_group.id
        end

      if !post.custom_fields[DiscoursePolicy::HAS_POLICY]
        post.custom_fields[DiscoursePolicy::HAS_POLICY] = true
        post.save_custom_fields
      end

      PostPolicy.transaction do
        post_policy.post_policy_groups = new_relations
        post_policy.save!
        if group_removal
          target_group, user_ids = group_removal
          target_group.bulk_remove(user_ids) if user_ids.present?
        end
      end
    end

    private

    attr_reader :post

    def eligible_post?
      allowed_user?(post&.user) && post.supports_policy? && !post.wiki?
    end

    def allowed_user?(user)
      user&.in_any_groups?(SiteSetting.create_policy_allowed_groups_map)
    end

    def can_manage_group?(user, group)
      user.present? && group.present? && user.guardian.can_edit_group?(group)
    end

    def extract_group_ids(policy_node)
      group_names = []
      group_names << policy_node["data-group"] if policy_node["data-group"]
      group_names.concat(policy_node["data-groups"].split(",")) if policy_node["data-groups"]
      Group.where(name: group_names).pluck(:id)
    end

    def find_target_group(policy_node)
      return if policy_node["data-add-users-to-group"].blank?

      Group.find_by_name(policy_node["data-add-users-to-group"])
    end

    def build_group_relations(post_policy:, new_group_ids:, existing_ids:)
      relations =
        post_policy.post_policy_groups.select do |relation|
          new_group_ids.include?(relation.group_id)
        end

      (new_group_ids - existing_ids).each do |group_id|
        relations << PostPolicyGroup.new(post_policy_id: post_policy.id, group_id: group_id)
      end

      relations
    end

    def apply_renew(post_policy:, policy_node:)
      renew_days = policy_node["data-renew"]
      if RENEW_DAYS_RANGE.cover?(renew_days.to_i) ||
           PostPolicy.renew_intervals.keys.include?(renew_days)
        post_policy.renew_days =
          PostPolicy.renew_intervals.keys.include?(renew_days) ? nil : renew_days
        post_policy.renew_interval = post_policy.renew_days.present? ? nil : renew_days
        post_policy.renew_start = nil

        if (renew_start = policy_node["data-renew-start"])
          begin
            renew_start = Date.parse(renew_start)
            raise ArgumentError if !RENEW_START_YEARS.cover?(renew_start.year)
            post_policy.renew_start = renew_start
            if !post_policy.next_renew_at || post_policy.next_renew_at < renew_start
              post_policy.next_renew_at = renew_start
            end
          rescue ArgumentError
          end
        else
          post_policy.next_renew_at = nil
        end
      else
        post_policy.renew_days = nil
        post_policy.renew_start = nil
        post_policy.next_renew_at = nil
      end
    end

    def apply_version(post_policy:, policy_node:, editor:)
      version = policy_node["data-version"]
      return if version.blank?

      old_version = post_policy.version || "1"
      return if version == old_version

      existing_target_group = post_policy.add_users_group
      removal =
        if existing_target_group.present? &&
             (editor == post.user || can_manage_group?(editor, existing_target_group))
          [existing_target_group, post_policy.accepted_policy_users.pluck(:user_id)]
        end

      post_policy.version = version
      removal
    end

    def apply_reminder(post_policy:, policy_node:)
      reminder = policy_node["data-reminder"]
      return if reminder.blank?

      post_policy.reminder = reminder
      post_policy.last_reminded_at ||= Time.zone.now
    end

    def sync_policy_node_attributes(policy_node:, post_policy:)
      policy_node.remove_attribute("data-group")
      set_or_delete_attr(
        policy_node,
        "data-groups",
        post_policy.groups.order(:id).pluck(:name).join(","),
      )
      set_or_delete_attr(policy_node, "data-version", post_policy.version || "1")
      set_or_delete_attr(
        policy_node,
        "data-renew",
        post_policy.renew_days&.to_s || post_policy.renew_interval,
      )
      set_or_delete_attr(
        policy_node,
        "data-renew-start",
        post_policy.renew_start&.strftime("%Y-%m-%d"),
      )
      set_or_delete_attr(policy_node, "data-reminder", post_policy.reminder)
      set_or_delete_attr(policy_node, "data-private", post_policy.private? ? "true" : nil)
      set_or_delete_attr(policy_node, "data-add-users-to-group", post_policy.add_users_group&.name)
    end

    def set_or_delete_attr(node, name, value)
      if value.present?
        node[name] = value
      else
        node.remove_attribute(name)
      end
    end

    def clear_policy
      return if post.blank?

      if post.custom_fields[DiscoursePolicy::HAS_POLICY] || post.post_policy&.persisted?
        post.custom_fields.delete(DiscoursePolicy::HAS_POLICY)
        post.save_custom_fields
        PostPolicy.where(post_id: post.id).destroy_all
        post.association(:post_policy).reset
      end
    end
  end
end
