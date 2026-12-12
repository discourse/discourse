import { trustHTML } from "@ember/template";
import { i18n } from "discourse-i18n";

const TITLE_SUBS = {
  all: "all_time",
  yearly: "this_year",
  quarterly: "this_quarter",
  monthly: "this_month",
  daily: "today",
  custom: "custom",
};

/** A period's name, such as "Month" for `monthly`. */
export function periodName(period) {
  return i18n("filters.top." + (TITLE_SUBS[period] || "this_week"));
}

/**
 * The first and last day a period covers, ending today or, with `fullDay`, yesterday. Null for
 * `all`, and for `custom` without both dates.
 */
export function periodBounds(period, { fullDay, startDate, endDate } = {}) {
  if (period === "custom") {
    return startDate && endDate
      ? { start: moment.utc(startDate), finish: moment.utc(endDate) }
      : null;
  }

  const finish = fullDay ? moment().utc().subtract(1, "days") : moment();

  switch (period) {
    case "yearly":
      return { start: finish.clone().subtract(1, "year"), finish };
    case "quarterly":
      return { start: finish.clone().subtract(3, "month"), finish };
    case "monthly":
      return { start: finish.clone().subtract(1, "month"), finish };
    case "weekly":
      return {
        start: fullDay
          ? finish.clone().subtract(1, "week")
          : finish.clone().subtract(6, "days"),
        finish,
      };
    case "daily":
      return { start: finish.clone(), finish };
  }

  return null;
}

/**
 * The dates a period covers, such as "Nov 1 – Dec 1" for `monthly`, ending today or, with
 * `fullDay`, yesterday. Empty for `all`, and for `custom` without both dates.
 */
export function periodDateRange(period, options = {}) {
  const bounds = periodBounds(period, options);
  if (!bounds) {
    return "";
  }

  if (period === "daily") {
    return bounds.finish.format(i18n("dates.full_no_year_no_time"));
  }

  const format =
    period === "yearly" || period === "custom"
      ? i18n("dates.long_with_year_no_time")
      : i18n("dates.long_no_year_no_time");
  return `${bounds.start.format(format)} – ${bounds.finish.format(format)}`;
}

export default function periodTitle(
  period,
  { showDateRange, fullDay, startDate, endDate } = {}
) {
  const title = periodName(period);

  if (!showDateRange) {
    return trustHTML(title);
  }

  const dateString = periodDateRange(period, { fullDay, startDate, endDate });

  return trustHTML(
    `<span class="date-section">${title}</span><span class='top-date-string'>${dateString}</span>`
  );
}
