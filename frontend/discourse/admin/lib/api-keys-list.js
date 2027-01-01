import normalizeApiKeyFilters from "discourse/admin/lib/normalize-api-key-filters";

// Sorting for the API keys list: created_at (newest first) is the default,
// so it's left out of the params; clicking the active column flips the
// direction.
export function activeApiKeyOrder(order) {
  return order === "created_at" || order === "last_used_at"
    ? order
    : "created_at";
}

export function isApiKeySortAscending(asc) {
  return asc === true || asc === "true";
}

export function nextApiKeySort({ order, asc }, column) {
  if (activeApiKeyOrder(order) === column) {
    const nextAsc = !isApiKeySortAscending(asc);
    return {
      order: column === "created_at" && !nextAsc ? null : column,
      asc: nextAsc ? "true" : null,
    };
  }

  return { order: column === "created_at" ? null : column, asc: null };
}

// Params for loading the API keys list.
export function apiKeyListParams({ order, asc, ...filters }) {
  const params = normalizeApiKeyFilters(filters);

  if (order === "created_at" || order === "last_used_at") {
    params.order = order;
  }

  if (isApiKeySortAscending(asc)) {
    params.asc = true;
  }

  return Object.keys(params).length ? params : undefined;
}
