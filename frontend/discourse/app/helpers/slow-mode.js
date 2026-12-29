import I18n, { i18n } from "discourse-i18n";

export function fromSeconds(seconds) {
  let initialSeconds = seconds;

  let hours = Math.trunc(initialSeconds / 3600);
  if (hours >= 1) {
    initialSeconds = initialSeconds - 3600 * hours;
  } else {
    hours = 0;
  }

  let minutes = Math.trunc(initialSeconds / 60);
  if (minutes >= 1) {
    initialSeconds = initialSeconds - 60 * minutes;
  } else {
    minutes = 0;
  }

  return { hours, minutes, seconds: initialSeconds };
}

export function toSeconds(hours, minutes, seconds) {
  const hoursAsSeconds = hours * 60 * 60;
  const minutesAsSeconds = minutes * 60;

  return seconds + hoursAsSeconds + minutesAsSeconds;
}

export function durationTextFromSeconds(seconds) {
  return moment.duration(seconds, "seconds").humanize();
}

export function intervalTextFromSeconds(seconds) {
  if (!seconds || seconds <= 0) {
    return "";
  }

  const { hours, minutes, seconds: remainingSeconds } = fromSeconds(seconds);

  if (hours > 0 && minutes === 0 && remainingSeconds === 0) {
    return i18n("topic.slow_mode_notice.units.hour", { count: hours });
  }

  if (hours === 0 && minutes > 0 && remainingSeconds === 0) {
    return i18n("topic.slow_mode_notice.units.minute", { count: minutes });
  }

  if (hours > 0 && minutes > 0 && remainingSeconds === 0) {
    return i18n("topic.slow_mode_notice.units.hours_and_minutes", {
      hours: i18n("topic.slow_mode_notice.units.hours_label", { count: hours }),
      minutes: i18n("topic.slow_mode_notice.units.minutes_label", {
        count: minutes,
      }),
    });
  }

  return durationTextFromSeconds(seconds);
}

export function formatSlowModeGroups(groups) {
  const names = (groups || []).map((group) => group.name).filter(Boolean);
  if (names.length === 0) {
    return "";
  }

  if (typeof Intl !== "undefined" && Intl.ListFormat) {
    const locale = I18n.currentLocale().replace(/_/g, "-");
    try {
      return new Intl.ListFormat(locale, {
        style: "long",
        type: "disjunction",
      }).format(names);
    } catch {
      return new Intl.ListFormat("en", {
        style: "long",
        type: "disjunction",
      }).format(names);
    }
  }

  return names.join(", ");
}

export function canPostAgainAt(lastPostedAt, durationSeconds) {
  if (!lastPostedAt || !durationSeconds) {
    return null;
  }

  return new Date(new Date(lastPostedAt).getTime() + durationSeconds * 1000);
}

export function remainingCooldownSeconds(
  user,
  durationSeconds,
  lastPostedAt,
  nowMs = Date.now()
) {
  if (!user || user.staff || !durationSeconds || !lastPostedAt) {
    return 0;
  }

  const threshold = canPostAgainAt(lastPostedAt, durationSeconds);
  if (!threshold) {
    return 0;
  }

  const remainingMs = threshold.getTime() - nowMs;
  return remainingMs > 0 ? Math.ceil(remainingMs / 1000) : 0;
}

export function cannotPostAgain(user, duration, last_posted_at) {
  if (!user || user.staff || !duration || !last_posted_at) {
    return false;
  }

  let threshold = new Date(last_posted_at);
  threshold = new Date(threshold.getTime() + duration * 1000);

  return new Date() < threshold;
}

export function formatCountdown(remainingSeconds) {
  const clamped = Math.max(0, Math.ceil(remainingSeconds));
  const hours = Math.floor(clamped / 3600);
  const minutes = Math.floor((clamped % 3600) / 60);
  const seconds = String(clamped % 60).padStart(2, "0");

  if (hours > 0) {
    return `${hours}:${String(minutes).padStart(2, "0")}:${seconds}`;
  }

  return `${minutes}:${seconds}`;
}

export function formatCooldownTime(date, { timezone } = {}) {
  if (!date) {
    return "";
  }

  const target = timezone ? moment.tz(date, timezone) : moment(date);
  const now = timezone ? moment.tz(timezone) : moment();

  if (target.isSame(now, "day")) {
    return target.format(i18n("dates.time"));
  }

  const formatKey = target.isSame(now, "year")
    ? "dates.long_no_year"
    : "dates.long_with_year";
  return target.format(i18n(formatKey));
}

export function formatSlowModeEndDate(
  date,
  { includeTime = false, timezone } = {}
) {
  if (!date) {
    return "";
  }

  const target = timezone ? moment.tz(date, timezone) : moment(date);
  const now = timezone ? moment.tz(timezone) : moment();
  const sameYear = target.isSame(now, "year");

  if (includeTime) {
    return target.format(
      i18n(sameYear ? "dates.long_no_year" : "dates.long_with_year")
    );
  }

  return target.format(
    i18n(
      sameYear ? "dates.long_no_year_no_time" : "dates.long_with_year_no_time"
    )
  );
}

export function isRestrictedBySlowMode(topic, user) {
  if (!topic || !topic.slow_mode_seconds || topic.slow_mode_seconds <= 0) {
    return false;
  }

  if (user?.staff) {
    return false;
  }

  if (topic.slow_mode_restricted !== undefined) {
    return Boolean(topic.slow_mode_restricted);
  }

  const allowedGroups = topic.slow_mode_allowed_groups;
  if (!allowedGroups || allowedGroups.length === 0) {
    return false;
  }

  if (!user) {
    return true;
  }

  const userGroupIds = new Set((user.groups || []).map((group) => group.id));
  return !allowedGroups.some((group) => userGroupIds.has(group.id));
}
