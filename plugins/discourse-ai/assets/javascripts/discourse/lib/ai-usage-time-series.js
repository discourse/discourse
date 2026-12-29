function emptyPeriodRow(period) {
  return {
    period,
    total_tokens: 0,
    total_cache_read_tokens: 0,
    total_cache_write_tokens: 0,
    total_request_tokens: 0,
    total_response_tokens: 0,
  };
}

function parsePeriod(value, period) {
  if (!value) {
    return null;
  }

  return period === "hour" ? moment(value) : moment.utc(value);
}

export function formatAiUsagePeriodLabel(value, period) {
  const date = parsePeriod(value, period);
  if (!date?.isValid()) {
    return "";
  }

  if (period === "hour") {
    return date.format("HH:00");
  } else if (period === "day") {
    return date.format("DD-MMM");
  } else {
    return date.format("MMM-YY");
  }
}

export function normalizeAiUsageTimeSeriesData(data, period, dateRange = {}) {
  if (!data?.length) {
    return [];
  }

  const normalized = [];
  let interval;
  let format;

  if (period === "hour") {
    interval = "hour";
    format = "YYYY-MM-DD HH:00:00";
  } else if (period === "day") {
    interval = "day";
    format = "YYYY-MM-DD";
  } else {
    interval = "month";
    format = "YYYY-MM";
  }

  const periodMoments = data.map((row) => parsePeriod(row.period, period));
  const rangeStart = parsePeriod(dateRange.start, period);
  const rangeEnd = parsePeriod(dateRange.end, period);
  const startCandidates = [rangeStart, ...periodMoments].filter((date) =>
    date?.isValid()
  );
  const endCandidates = [rangeEnd, ...periodMoments].filter((date) =>
    date?.isValid()
  );
  const startDate = moment.min(startCandidates).clone().startOf(interval);
  const endDate = moment.max(endCandidates).clone().startOf(interval);

  const dataMap = new Map(
    data.map((row) => [parsePeriod(row.period, period).format(format), row])
  );

  for (
    let currentMoment = startDate.clone();
    currentMoment.isSameOrBefore(endDate, interval);
    currentMoment.add(1, interval)
  ) {
    const dateKey = currentMoment.format(format);
    const existingData = dataMap.get(dateKey);

    normalized.push(existingData || emptyPeriodRow(currentMoment.format()));
  }

  if (normalized.length === 1) {
    const periodMoment = parsePeriod(normalized[0].period, period);

    return [
      emptyPeriodRow(periodMoment.clone().subtract(1, interval).format()),
      normalized[0],
      emptyPeriodRow(periodMoment.clone().add(1, interval).format()),
    ];
  }

  return normalized;
}
