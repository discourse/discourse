import moment from "moment";
import getURL from "discourse/lib/get-url";

const parameter = "event_occurrence";

export function occurrenceLink(event, reference) {
  const url = new URL(getURL(event.post.url), window.location.origin);
  url.searchParams.set(parameter, `${event.id}_${reference}`);
  return url.href;
}

export function eventLink(event, startsAt, allDay, occurrenceKey) {
  if (!event.post?.url) {
    return;
  }
  if (!event.recurrence || !startsAt) {
    return getURL(event.post.url);
  }

  if (occurrenceKey) {
    return occurrenceLink(event, occurrenceKey);
  }

  const start = allDay
    ? moment.utc(startsAt, "YYYY-MM-DD")
    : moment.tz(startsAt, event.timezone || "UTC");
  return occurrenceLink(event, start.toISOString());
}

export function linkedOccurrence(event) {
  const value = new URLSearchParams(window.location.search).get(parameter);
  const prefix = `${event.id}_`;
  if (!value?.startsWith(prefix)) {
    return;
  }

  const start = value.slice(prefix.length);
  if (/^(?:r[1-9]\d*\.)?\d+:\d{4}-\d{2}-\d{2}$/.test(start)) {
    return { occurrenceKey: start };
  }
  if (/^\d{4}-\d{2}-\d{2}T/.test(start) && Number.isFinite(Date.parse(start))) {
    return { startsAt: start };
  }
}
