# frozen_string_literal: true

module DiscoursePolicy
  module PostExtension
    extend ActiveSupport::Concern

    QUOTE_START = /\[(?:quote|chat)/i

    prepended do
      has_one :post_policy, dependent: :destroy
      after_save :apply_submitted_policy, if: :saved_change_to_raw?
    end

    private

    def apply_submitted_policy
      return if !SiteSetting.policy_enabled || user_submitted_raw != raw || !raw.match?(/policy/i)

      doc = cooked_fragment(raw.partition(QUOTE_START).first)
      policy = PostPolicySync.policy_node(doc)
      previous_policies = cooked_fragment(raw_before_last_save.to_s).css(".policy")
      return if policy.nil? || previous_policies.any? { |previous| previous.to_h == policy.to_h }

      PostPolicySync.call(doc:, post: self, submitted: true)
    rescue StandardError => error
      association(:post_policy).reset
      Discourse.warn_exception(error, message: "Failed to apply the policy in post #{id}")
    end

    def cooked_fragment(text)
      Nokogiri::HTML5.fragment(PrettyText.cook(text))
    end
  end
end
