const FILTERS = [
  "username",
  "created_by_id",
  "created_from",
  "created_through",
];

export default function normalizeApiKeyFilters(params) {
  const filters = {};
  for (const name of FILTERS) {
    const value = params[name];
    const normalized = value?.toString().trim();
    if (normalized) {
      filters[name] = normalized;
    }
  }
  return filters;
}
