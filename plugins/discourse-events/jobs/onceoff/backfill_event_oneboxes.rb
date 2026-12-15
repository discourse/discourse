# frozen_string_literal: true

module Jobs
  # Events only gain a stored onebox when their link is saved or they open.
  class BackfillEventOneboxes < ::Jobs::Onceoff
    def execute_onceoff(args)
      events = DiscourseEvents::Events::Event.visible

      events
        .where(livestream: true)
        .or(events.where.not(recording_url: [nil, ""]))
        .find_each do |event|
          event.warm_livestream_onebox
          event.warm_recording_onebox
        end
    end
  end
end
