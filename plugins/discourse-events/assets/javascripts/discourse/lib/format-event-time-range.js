export default function formatEventTimeRange(startsAt, endsAt, timezone) {
  let value = startsAt.format("LT");

  if (endsAt?.isValid()) {
    if (startsAt.utcOffset() !== endsAt.utcOffset()) {
      value += ` (${timezoneLabel(startsAt, timezone)})`;
    }
    const format = startsAt.isSame(endsAt, "day") ? "LT" : "ll LT";
    value = `${value} → ${endsAt.format(format)}`;
  }

  return `${value} (${timezoneLabel(endsAt?.isValid() ? endsAt : startsAt, timezone)})`;
}

// Zones without a common abbreviation format as a bare offset like "-03", so the location reads better
function timezoneLabel(date, timezone) {
  const abbreviation = date.format("z");
  if (!/^[+-]/.test(abbreviation)) {
    return abbreviation;
  }

  return timezone.split("/").pop().replaceAll("_", " ");
}
