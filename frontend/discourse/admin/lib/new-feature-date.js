// The day a feature was released. Release dates are midnight UTC, so they are
// read in UTC: west of it they'd be the day (or month) before.
export function newFeatureDate(feature) {
  return moment.utc(feature.released_at || feature.created_at);
}
