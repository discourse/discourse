# frozen_string_literal: true

module DiscoursePolicy
  module PostExtension
    extend ActiveSupport::Concern

    prepended do
      has_one :post_policy, dependent: :destroy
      after_save :sync_submitted_policy
    end

    def supports_policy?
      user&.human? && !via_email? && !system_message? && action_code.blank?
    end

    private

    def sync_submitted_policy
      return if !SiteSetting.policy_enabled || !saved_change_to_raw? || user_submitted_raw != raw

      PostPolicySync.call(post: self, previous_raw: raw_before_last_save)
    end
  end
end
