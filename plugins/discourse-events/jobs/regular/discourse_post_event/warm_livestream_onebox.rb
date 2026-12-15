# frozen_string_literal: true

module Jobs
  # Feeds EventSerializer#livestream_onebox.
  class WarmLivestreamOnebox < WarmEventOnebox
    private

    def find_event(args)
      return super if args[:event_date_id].nil?

      event_date =
        DiscourseEvents::Events::EventDate.pending.find_by(
          id: args[:event_date_id],
          event_id: args[:event_id],
        )
      event_date.event if event_date&.open_for_livestream_onebox_refresh?
    end

    def link(event)
      event.livestream_url if event.livestream_onebox_eligible?
    end
  end
end
