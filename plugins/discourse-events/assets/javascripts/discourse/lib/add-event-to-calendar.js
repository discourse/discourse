import { downloadCalendar } from "discourse/lib/download-calendar";
import eventCalendarDetails from "./event-calendar-details.js";

export default function addEventToCalendar(
  event,
  occurrence,
  { series = false } = {}
) {
  downloadCalendar(
    event.name || event.post.topic.title,
    [
      {
        startsAt: occurrence?.starts_at ?? event.startsAt,
        endsAt: occurrence ? occurrence.ends_at : event.endsAt,
        timezone: event.timezone,
        allDay: event.allDay,
      },
    ],
    {
      rrule:
        occurrence ||
        (!series &&
          event.watchingInvitee?.status === "going" &&
          !event.watchingInvitee.recurring)
          ? null
          : event.rrule,
      location: event.location,
      details: eventCalendarDetails(event),
    }
  );
}
