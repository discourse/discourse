# frozen_string_literal: true

module DiscourseNarrativeBot
  module PostGuardianExtension
    def can_create_post?(parent)
      if SiteSetting.discourse_narrative_bot_enabled && parent.try(:subtype) == "system_message" &&
           parent.try(:user) == DiscourseNarrativeBot::Base.new.discobot_user
        return can_see_topic?(parent)
      end

      super
    end
  end
end
