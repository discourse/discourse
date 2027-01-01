import { PERIOD_CUSTOM } from "discourse/admin/lib/dashboard-date-range";
import { i18n } from "discourse-i18n";

// The period search logs show by default (list and term pages).
export const DEFAULT_PERIOD = "yearly";
export const DEFAULT_SEARCH_TYPE = "all";

const PERIODS = [
  { id: "all", labelKey: "filters.top.all.title" },
  {
    id: "yearly",
    labelKey: "date_range_picker.presets.last_year",
    ago: [1, "year"],
  },
  {
    id: "quarterly",
    labelKey: "date_range_picker.presets.last_3_months",
    ago: [3, "months"],
  },
  {
    id: "monthly",
    labelKey: "date_range_picker.presets.last_30_days",
    ago: [1, "month"],
  },
  {
    id: "weekly",
    labelKey: "date_range_picker.presets.last_7_days",
    ago: [1, "week"],
  },
  { id: "daily", labelKey: "filters.top.today", ago: [0, "days"] },
];

export function searchLogPeriods() {
  return PERIODS.map(({ id, labelKey }) => ({ id, label: i18n(labelKey) }));
}

/** The dates the calendar marks, none for all time. */
export function searchLogDates({ period, startDate, endDate }) {
  if (startDate && endDate) {
    return {
      period: PERIOD_CUSTOM,
      from: moment(startDate).toDate(),
      to: moment(endDate).toDate(),
    };
  }
  const ago = PERIODS.find(({ id }) => id === period)?.ago;
  return {
    period,
    from:
      ago &&
      moment()
        .subtract(...ago)
        .toDate(),
    to: ago && new Date(),
  };
}

/** The request's dates: the ones picked, else the period's. */
export function searchLogRange({ period, startDate, endDate }) {
  return startDate && endDate
    ? { start_date: startDate, end_date: endDate }
    : { period };
}

export function searchTypeOptions(siteSettings, { clickThrough } = {}) {
  return [
    { value: "all", key: "all_search_types" },
    { value: "non_staff_only" },
    siteSettings.improved_crawler_detection && { value: "human_only" },
    { value: "header" },
    { value: "full_page" },
    clickThrough && { value: "click_through_only" },
  ]
    .filter(Boolean)
    .map(({ value, key }) => ({
      value,
      label: i18n(`admin.logs.search_logs.types.${key ?? value}`),
    }));
}
