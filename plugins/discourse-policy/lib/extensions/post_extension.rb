# frozen_string_literal: true

module DiscoursePolicy
  module PostExtension
    extend ActiveSupport::Concern

    prepended { has_one :post_policy, dependent: :destroy }

    def supports_policy?
      user&.human? && !via_email? && !system_message? && action_code.blank?
    end
  end
end
