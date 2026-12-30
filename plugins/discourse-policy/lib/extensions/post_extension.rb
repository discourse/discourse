# frozen_string_literal: true

module DiscoursePolicy
  module PostExtension
    extend ActiveSupport::Concern

    AUTHORED_TEXT = "policy_authored_text"
    QUOTED_TEXT = %r{\[/(?:quote|chat)\]}i

    prepended do
      has_one :post_policy, dependent: :destroy
      after_save :record_authored_text, if: :saved_change_to_raw?
    end

    # True only when nobody except the post's author and admins has written its text.
    def authored_text?(text = raw)
      custom_fields[AUTHORED_TEXT] == authored_text_digest(text)
    end

    private

    def record_authored_text
      previous_raw = raw_before_last_save

      if SiteSetting.policy_enabled && user_submitted_raw == raw &&
           (acting_user == user || acting_user&.admin?) &&
           (previous_raw.nil? || authored_text?(previous_raw)) && !raw.match?(QUOTED_TEXT) &&
           user&.in_any_groups?(SiteSetting.create_policy_allowed_groups_map)
        custom_fields[AUTHORED_TEXT] = authored_text_digest(raw)
      else
        custom_fields.delete(AUTHORED_TEXT)
      end

      save_custom_fields
    end

    def authored_text_digest(text)
      Digest::SHA256.hexdigest("#{user_id}:#{text}")
    end
  end
end
