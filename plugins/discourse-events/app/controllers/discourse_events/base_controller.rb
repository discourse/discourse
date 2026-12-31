# frozen_string_literal: true

module DiscourseEvents
  class BaseController < ::ApplicationController
    requires_plugin DiscourseEvents::PLUGIN_NAME
    before_action :ensure_discourse_post_event_enabled

    private

    def ensure_discourse_post_event_enabled
      raise Discourse::NotFound if !SiteSetting.discourse_post_event_enabled
    end

    def find_visible_event!(id)
      event = Events::Event.find_by(id:)
      raise Discourse::NotFound if event.blank? || !guardian.can_see?(event.post)
      event
    end
  end
end
