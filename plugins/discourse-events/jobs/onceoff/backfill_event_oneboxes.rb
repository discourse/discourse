# frozen_string_literal: true

module Jobs
  # Events only gain a stored onebox when their link is saved or they open.
  class BackfillEventOneboxes < ::Jobs::Onceoff
    def execute_onceoff(args)
      DiscourseEvents::Events::Event.visible.with_embedded_link.find_each do |event|
        event.warm_livestream_onebox
        event.warm_recording_onebox
      end
    end
  end
end
