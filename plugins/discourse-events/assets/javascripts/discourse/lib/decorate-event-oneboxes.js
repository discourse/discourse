import moment from "moment";
import { i18n } from "discourse-i18n";
import formatEventTimeRange from "./format-event-time-range.js";

const HEX_COLOR = /^[0-9a-f]{6}$/i;

/**
 * @param {Element} element
 * @param {string} timezone - the viewer's timezone
 * @param {Object} [occurrences] - current occurrences of recurring events, keyed by
 *   onebox source URL, for oneboxes whose cooked occurrence has passed
 */
export default function decorateEventOneboxes(
  element,
  timezone,
  occurrences = {}
) {
  element.querySelectorAll(".discourse-event-onebox").forEach((onebox) => {
    applyImageStyles(onebox);

    const src = onebox.closest("aside.onebox")?.dataset.oneboxSrc;
    const occurrence = (src && occurrences?.[src]) || {
      starts_at: onebox.dataset.eventStartsAt,
      ends_at: onebox.dataset.eventEndsAt,
    };

    const allDay = onebox.dataset.eventAllDay === "true";
    let startsAt = parseDate(occurrence.starts_at, allDay);
    if (!startsAt?.isValid()) {
      return;
    }

    let endsAt = parseDate(occurrence.ends_at, allDay);

    onebox
      .querySelector(".discourse-event-onebox__date")
      ?.setAttribute("datetime", occurrence.starts_at);

    if (!allDay) {
      startsAt = startsAt.tz(timezone);
      endsAt = endsAt?.tz(timezone);
    }

    onebox.querySelector(".discourse-event-onebox__month").textContent =
      startsAt.format("MMM");
    onebox.querySelector(".discourse-event-onebox__day").textContent =
      startsAt.format("D");
    onebox.querySelector(".discourse-event-onebox__time-text").textContent =
      allDay
        ? formatAllDay(startsAt, endsAt)
        : formatEventTimeRange(startsAt, endsAt, timezone);
  });
}

function applyImageStyles(onebox) {
  const image = onebox.querySelector(".discourse-event-onebox__image");
  if (!image) {
    return;
  }

  const color = image.dataset.dominantColor;
  if (HEX_COLOR.test(color ?? "")) {
    onebox.style.setProperty("--event-onebox-image-color", `#${color}`);
  }

  const width = parseInt(image.getAttribute("width"), 10);
  const height = parseInt(image.getAttribute("height"), 10);
  if (width > 0 && height > 0) {
    onebox.style.setProperty("--event-onebox-image-ratio", height / width);
    onebox.style.setProperty("--event-onebox-image-height", `${height}px`);
  }
}

function formatAllDay(startsAt, endsAt) {
  if (!endsAt?.isValid() || startsAt.isSame(endsAt, "day")) {
    return i18n("discourse_post_event.onebox.all_day");
  }

  return i18n("discourse_post_event.onebox.all_day_range", {
    start: startsAt.format("ll"),
    end: endsAt.format("ll"),
  });
}

function parseDate(value, allDay) {
  if (!value) {
    return null;
  }

  return allDay ? moment(value, "YYYY-MM-DD", true) : moment.parseZone(value);
}
