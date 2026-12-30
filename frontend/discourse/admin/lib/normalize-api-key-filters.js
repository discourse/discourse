const STRING_FILTERS = [
  "username",
  "created_by_id",
  "created_from",
  "created_through",
];

export default function normalizeApiKeyFilters(params) {
  const filters = {};
  for (const name of STRING_FILTERS) {
    const value = params[name];
    const normalized = value?.toString().trim();
    if (normalized) {
      filters[name] = normalized;
    }
  }

  if (params.uses_default?.toString().trim() === "true") {
    filters.uses_default = "true";
  }

  return filters;
}
