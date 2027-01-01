# frozen_string_literal: true

module DiscoursePolicy
  class PostPolicySync
    QUOTE_TAG =
      %r{\[(?:quote[\s\p{Z}\uFEFF=\]]|chat\b[^\n]*quote\s*=|details\b[^\n]*\sai\])|<details\b[^>]*ai-quote|\]\(https://slack\.com/archives/}i
    OPTIONS = %w[
      data-group
      data-groups
      data-version
      data-renew
      data-renew-start
      data-reminder
      data-private
      data-add-users-to-group
    ]

    def self.submit(post:, previous_raw:)
      return if !post.raw.match?(/policy/i)

      doc = cooked_fragment(post.raw)
      policy = options(policy_node(doc))
      return if policy.nil? || !typed?(raw: post.raw, policy:)

      previous_doc = cooked_fragment(previous_raw)
      previous_policy = policy_node(previous_doc)
      return if options(previous_policy) == policy

      sync = new(doc:, post:, submitted: true)
      if count_policies(doc, policy) <= count_policies(previous_doc, policy)
        return sync.clear_policy
      end

      sync.call if sync.applied?(previous_policy)
    rescue StandardError => error
      post.association(:post_policy).reset
      Discourse.warn_exception(error, message: "Failed to apply the policy in post #{post.id}")
    end

    def self.reconcile(doc:, post:)
      Post.transaction do
        current_raw = Post.with_deleted.lock.where(id: post.id).pick(:raw)
        new(doc:, post:, submitted: false).call if current_raw == post.raw
      end
    end

    def self.policy_node(doc)
      doc.search(".policy").find { |node| node.ancestors("blockquote").none? }
    end

    def self.options(policy_node)
      policy_node
        &.to_h
        &.slice(*OPTIONS)
        &.transform_values { |value| value.gsub("&lt;", "<").tr('"', "”").squish }
        &.compact_blank
    end

    def self.count_policies(doc, policy)
      doc.css(".policy").count { |node| options(node) == policy }
    end

    def self.typed?(raw:, policy:)
      text = "#{raw.split(QUOTE_TAG, 2).first}\n[/policy]"

      [text, text.gsub("<", "&lt;")].all? do |typed_text|
        options(policy_node(cooked_fragment(typed_text))) == policy
      end
    end

    def self.cooked_fragment(text)
      Nokogiri::HTML5.fragment(PrettyText.cook(text))
    end

    private_class_method :new, :options, :count_policies, :typed?, :cooked_fragment

    def initialize(doc:, post:, submitted:)
      @doc = doc
      @post = post
      @submitted = submitted
    end

    def call
      return clear_policy unless eligible_post?

      policy_node = self.class.policy_node(doc)
      return clear_policy if policy_node.blank?

      existing_policy = post.post_policy

      if !submitted
        return clear_policy if existing_policy.nil?
        return sync_policy_node_attributes(policy_node:, post_policy: existing_policy)
      end

      editor = resolve_editor
      editor_allowed = allowed_user?(editor)

      if !editor_allowed
        if existing_policy&.persisted?
          sync_policy_node_attributes(policy_node:, post_policy: existing_policy)
          return
        end
        return clear_policy
      end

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

      if grant_changed && author_can_manage_target && !editor_can_manage_target
        if existing_policy&.persisted?
          sync_policy_node_attributes(policy_node:, post_policy: existing_policy)
          return
        end
        return clear_policy
      end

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

      PostPolicy.transaction(requires_new: true) do
        post_policy.post_policy_groups = new_relations
        post_policy.save!
        if group_removal
          target_group, user_ids = group_removal
          DB.after_commit { target_group.bulk_remove(user_ids) } if user_ids.present?
        end
      end

      if !post.custom_fields[DiscoursePolicy::HAS_POLICY]
        post.custom_fields[DiscoursePolicy::HAS_POLICY] = true
        post.save_custom_fields
      end
    end

    def applied?(policy_node)
      return true if policy_node.nil?

      policy = post.post_policy
      if (extract_group_ids(policy_node) - policy&.post_policy_groups.to_a.map(&:group_id)).any?
        return false
      end

      target_group = find_target_group(policy_node)
      !can_manage_group?(post.user, target_group) || target_group.id == policy&.add_users_to_group
    end

    def clear_policy
      return if post.blank?

      if post.custom_fields[DiscoursePolicy::HAS_POLICY] || post.post_policy&.persisted?
        post.custom_fields.delete(DiscoursePolicy::HAS_POLICY)
        post.save_custom_fields
        PostPolicy.where(post_id: post.id).destroy_all
      end
    end

    private

    attr_reader :doc, :post, :submitted

    def eligible_post?
      allowed_user?(post&.user) && !post.system_message? && !post.wiki?
    end

    def allowed_user?(user)
      user&.in_any_groups?(SiteSetting.create_policy_allowed_groups_map)
    end

    def can_manage_group?(user, group)
      user.present? && group.present? && user.guardian.can_edit_group?(group)
    end

    def resolve_editor
      principal_id =
        if post.respond_to?(:rendering_user_id) && post.rendering_user_id.present?
          post.rendering_user_id
        elsif post.last_editor_id == Discourse::SYSTEM_USER_ID
          post
            .revisions
            .where.not(user_id: [nil, Discourse::SYSTEM_USER_ID])
            .reorder(number: :desc)
            .limit(1)
            .pick(:user_id) || post.user_id
        else
          post.last_editor_id
        end
      return post.user if principal_id.nil? || principal_id == post.user_id

      User.find_by(id: principal_id)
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
      if renew_days.to_i > 0 || PostPolicy.renew_intervals.keys.include?(renew_days)
        post_policy.renew_days =
          PostPolicy.renew_intervals.keys.include?(renew_days) ? nil : renew_days
        post_policy.renew_interval = post_policy.renew_days.present? ? nil : renew_days
        post_policy.renew_start = nil

        if (renew_start = policy_node["data-renew-start"])
          begin
            renew_start = Date.parse(renew_start)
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
      post_policy.reminder = policy_node["data-reminder"].presence
      post_policy.last_reminded_at =
        post_policy.reminder && (post_policy.last_reminded_at || Time.zone.now)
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
  end
end
