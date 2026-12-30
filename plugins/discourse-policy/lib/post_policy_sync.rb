# frozen_string_literal: true

module DiscoursePolicy
  class PostPolicySync
    RENEW_DAYS_RANGE = 1..36_500
    RENEW_START_YEARS = 1..9999
    AUTHORED_TEXT = "policy_authored_text"

    def self.call(post:, previous_raw:)
      new(post).call(previous_raw)
    end

    def self.reconcile(doc:, post:)
      new(post).reconcile(doc)
    end

    def self.copy(from:, to:)
      if from.post_policy && [from, to].all? { |post| !post.wiki? && post.supports_policy? }
        from.post_policy.copy_to(to)
      else
        clear(to)
      end
    end

    def self.clear(post)
      new(post).clear
    end

    def self.forget_authored_text(post)
      new(post).forget_authored_text
    end

    def initialize(post)
      @post = post
    end

    def reconcile(doc)
      Post.transaction do
        current_raw = Post.with_deleted.lock.where(id: post.id).pick(:raw)
        apply_rendered_policy(doc) if current_raw == post.raw
      end
    end

    def call(previous_raw)
      authored = authored_text?(previous_raw)
      authored && author_or_admin_submitted? ? record_authored_text : forget_authored_text
      return clear unless eligible_post?

      editor = post.acting_user
      return if !allowed_user?(editor)

      policy_node = PolicyMarkup.submitted_policy(post.raw)
      if policy_node.blank?
        clear if PolicyMarkup.submitted_policy(previous_raw)
        return
      end

      existing_policy = post.post_policy
      existing_ids = existing_policy ? existing_policy.post_policy_groups.pluck(:group_id) : []
      new_group_ids = extract_group_ids(policy_node)
      add_to_group = find_target_group(policy_node)

      if (add_to_group && !authored) || !can_add_groups?(previous_raw)
        new_group_ids &= existing_ids
        add_to_group = nil if add_to_group&.id != existing_policy&.add_users_to_group
      end
      return clear if new_group_ids.empty?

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
      group_removal = users_to_remove(post_policy:, policy_node:, editor:)
      apply_version(post_policy:, policy_node:)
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

    def clear
      return if post.blank?

      if post.custom_fields[DiscoursePolicy::HAS_POLICY] || post.post_policy&.persisted?
        post.custom_fields.delete(DiscoursePolicy::HAS_POLICY)
        post.save_custom_fields
        PostPolicy.where(post_id: post.id).destroy_all
        post.association(:post_policy).reset
      end
    end

    def forget_authored_text
      post.custom_fields.delete(AUTHORED_TEXT)
      post.save_custom_fields
    end

    private

    attr_reader :post

    def authored_text?(raw)
      raw.nil? || post.custom_fields[AUTHORED_TEXT] == authored_text_digest(raw)
    end

    def author_or_admin_submitted?
      eligible_post? && (post.acting_user == post.user || post.acting_user&.admin?) &&
        !PolicyMarkup.quotes_others?(post.raw)
    end

    def record_authored_text
      post.custom_fields[AUTHORED_TEXT] = authored_text_digest(post.raw)
      post.save_custom_fields
    end

    def authored_text_digest(raw)
      Digest::SHA256.hexdigest("#{post.user_id}:#{raw}")
    end

    def eligible_post?
      allowed_user?(post&.user) && post.supports_policy? && !post.wiki?
    end

    def apply_rendered_policy(doc)
      policy_node = PolicyMarkup.policy_nodes(doc).first
      post_policy = post.post_policy
      return clear if !eligible_post? || policy_node.blank? || post_policy.blank?

      group_ids = post_policy.group_ids & extract_group_ids(policy_node)
      return clear if group_ids.empty?

      post_policy.post_policy_groups.where.not(group_id: group_ids).destroy_all
      target_group = find_target_group(policy_node)
      if post_policy.add_users_to_group != target_group&.id ||
           !can_manage_group?(post.user, target_group)
        post_policy.add_users_to_group = nil
      end
      post_policy.private ||= policy_node["data-private"] == "true"
      apply_version(post_policy:, policy_node:)
      post_policy.save!
    end

    def allowed_user?(user)
      user&.in_any_groups?(SiteSetting.create_policy_allowed_groups_map)
    end

    def can_manage_group?(user, group)
      user.present? && group.present? && user.guardian.can_edit_group?(group)
    end

    def can_add_groups?(previous_raw)
      return false if PolicyMarkup.quotes_others?(post.raw)

      case PolicyMarkup.tag_count(previous_raw)
      when 0
        true
      when 1
        grants_only_stored_groups?(PolicyMarkup.submitted_policy(previous_raw))
      else
        false
      end
    end

    def grants_only_stored_groups?(policy_node)
      post_policy = post.post_policy
      return false if policy_node.blank?

      (extract_group_ids(policy_node) - (post_policy&.group_ids || [])).empty? &&
        find_target_group(policy_node)&.id == post_policy&.add_users_to_group
    end

    def extract_group_names(policy_node)
      [policy_node["data-group"], *policy_node["data-groups"]&.split(",")].compact
    end

    def extract_group_ids(policy_node)
      Group.where(name: extract_group_names(policy_node)).pluck(:id)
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
        post_policy.renew_interval = nil
        post_policy.renew_start = nil
        post_policy.next_renew_at = nil
      end
    end

    def version_changed?(post_policy:, policy_node:)
      policy_node["data-version"].present? &&
        policy_node["data-version"] != (post_policy.version || "1")
    end

    def apply_version(post_policy:, policy_node:)
      return if !version_changed?(post_policy:, policy_node:)

      post_policy.version = policy_node["data-version"]
    end

    def users_to_remove(post_policy:, policy_node:, editor:)
      target_group = post_policy.add_users_group
      return if target_group.blank? || !version_changed?(post_policy:, policy_node:)
      return if editor != post.user && !can_manage_group?(editor, target_group)

      [target_group, post_policy.accepted_policy_users.pluck(:user_id)]
    end

    def apply_reminder(post_policy:, policy_node:)
      post_policy.reminder = policy_node["data-reminder"].presence
      post_policy.last_reminded_at ||= Time.zone.now if post_policy.reminder
    end
  end
end
