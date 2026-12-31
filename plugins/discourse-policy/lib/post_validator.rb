# frozen_string_literal: true

module DiscoursePolicy
  class PostValidator
    def initialize(post)
      @post = post
    end

    def validate_post
      new_raw = @post.raw
      return true if [new_raw, @post.raw_was].none? { |raw| raw&.match?(/policy/i) }

      old_policies =
        extract_policies(@post.new_record? ? @post.cooked : PrettyText.cook(@post.raw_was.to_s, {}))
      new_policies = extract_policies(PrettyText.cook(new_raw, {}))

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

    def extract_policies(cooked)
      return [] if cooked.blank?

      Nokogiri::HTML5
        .fragment(cooked)
        .css("div.policy")
        .reject { |p| p.ancestors("blockquote").any? }
        .map(&:to_html)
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
