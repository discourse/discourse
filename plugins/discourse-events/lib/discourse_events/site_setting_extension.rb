# frozen_string_literal: true

module DiscourseEvents
  module SiteSettingExtension
    def set_and_log(name, value, user = Discourse.system_user, detailed_message = nil)
      result = super

      if result && name.to_sym == :discourse_post_event_recurring_topic_mode
        DiscourseEvent.trigger(
          :discourse_post_event_recurring_topic_mode_changed_by_user,
          result.previous_value,
          result.new_value,
          user,
        )
      end

      result
    end
  end
end
