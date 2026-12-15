# frozen_string_literal: true

module Jobs
  # A stored onebox stops being served when the settings it was generated under
  # change, so they are all generated again.
  class RefreshEventOneboxes < ::Jobs::Base
    def execute(args)
      DiscourseEvents::Events::Event.visible.with_embedded_link.find_each do |event|
        event.warm_livestream_onebox(refresh: true)
        event.warm_recording_onebox(refresh: true)
      end
    end
  end
end
