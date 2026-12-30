# frozen_string_literal: true

module DiscoursePolicy
  class PostValidator
    def initialize(post)
      @post = post
    end

    def validate_post
      old_policies = extract_policies(@post.raw_was)
      new_policies = extract_policies(@post.raw)

      if @post.wiki? && new_policies.present?
        @post.errors.add(:base, I18n.t("discourse_policy.errors.policy_cannot_be_wiki"))
        return false
      end

      return true if old_policies == new_policies

      if !user_allowed?(@post.acting_user) || !user_allowed?(@post.user) ||
           !acting_user_can_manage_target_groups?(old_policies, new_policies)
        @post.errors.add(:base, I18n.t("discourse_policy.errors.no_policy_permission"))
        return false
      end

      true
    end

    private

    def extract_policies(raw)
      return [] if PolicyMarkup.quotes_others?(raw) && @post.post_policy.blank?

      PolicyMarkup.rendered_policies(raw).map(&:to_html)
    end

    def acting_user_can_manage_target_groups?(old_policies, new_policies)
      old_grants = old_policies.map { |policy| policy_grant_attributes(policy) }

      new_policies.each_with_index.all? do |policy, index|
        grant = policy_grant_attributes(policy)
        target_group_name = grant.first
        next true if target_group_name.blank? || grant == old_grants[index]

        target_group = Group.find_by_name(target_group_name)

        !target_group || !Guardian.new(@post.user).can_edit_group?(target_group) ||
          Guardian.new(@post.acting_user).can_edit_group?(target_group)
      end
    end

    def policy_grant_attributes(policy)
      node = Nokogiri::HTML5.fragment(policy).at_css("div.policy")
      %w[data-add-users-to-group data-group data-groups].map { |attribute| node[attribute] }
    end

    def user_allowed?(user)
      user&.in_any_groups?(SiteSetting.create_policy_allowed_groups_map)
    end
  end
end
