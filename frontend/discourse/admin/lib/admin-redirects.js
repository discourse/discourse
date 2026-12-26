// Old admin URLs and where their pages live now, as lib/admin_redirects.rb
// has them on the server. The app uses the same entries for links to old URLs
// it follows in place: core's from config/admin_redirects.yml (sent with the
// admin navigation's map), plugins' from the `redirects` of their
// config/admin_features.yml (sent with the admin features).
import { adminIaData } from "discourse/admin/lib/admin-ia-sections";
import PreloadStore from "discourse/lib/preload-store";

let exact;
let patterns;

export function adminRedirectEntries() {
  return [
    ...(adminIaData().redirects ?? []),
    ...(PreloadStore.get("adminFeatures")?.redirects ?? []),
  ];
}

export function resetAdminRedirects() {
  exact = patterns = null;
}

function normalize(path) {
  return path.length > 1 ? path.replace(/\/$/, "") : path;
}

function load() {
  if (exact) {
    return;
  }
  exact = new Map();
  patterns = [];
  for (const entry of adminRedirectEntries()) {
    if (entry.from.includes(":")) {
      patterns.push({ entry, segments: normalize(entry.from).split("/") });
    } else if (!exact.has(normalize(entry.from))) {
      exact.set(normalize(entry.from), entry);
    }
  }
}

function match(pattern, segments) {
  if (pattern.length !== segments.length) {
    return;
  }
  const params = {};
  for (const [index, expected] of pattern.entries()) {
    const actual = segments[index];
    if (expected.startsWith(":")) {
      if (!actual) {
        return;
      }
      params[expected.slice(1)] = actual;
    } else if (expected !== actual) {
      return;
    }
  }
  return params;
}

function substitute(value, params) {
  return Object.entries(params).reduce(
    (result, [name, actual]) => result.replaceAll(`:${name}`, actual),
    value
  );
}

// All settings, filtered as a link to an old page of settings asked.
export function allSettingsFor(filter) {
  return `/admin/all-settings?${new URLSearchParams({ filter })}`;
}

function build(entry, params, queryString) {
  const visited = new URLSearchParams(queryString);
  if (entry.settings && visited.get("filter")) {
    return allSettingsFor(visited.get("filter"));
  }

  const [path, targetQuery] = entry.to.split("?");
  const query = new URLSearchParams(targetQuery);
  for (const [key, value] of [...query]) {
    query.set(key, substitute(value, params));
  }

  const words = [];
  for (const [param, prefix] of Object.entries(entry.filter_words ?? {})) {
    const value = visited.get(param);
    visited.delete(param);
    if (value) {
      words.push(`${prefix}${value}`);
    }
  }
  for (const [key, value] of visited) {
    query.set(key, value);
  }
  if (words.length) {
    query.set(
      "filter",
      [...words, visited.get("filter")].filter(Boolean).join(" ")
    );
  }
  for (const [key, value] of [...query]) {
    if (!value) {
      query.delete(key);
    }
  }

  const search = query.toString();
  const target = path
    .split("/")
    .map((segment) => substitute(segment, params))
    .join("/");
  return search ? `${target}?${search}` : target;
}

function findEntry(rawPath) {
  load();
  const path = normalize(rawPath);
  if (exact.has(path)) {
    return { entry: exact.get(path), params: {} };
  }
  const segments = path.split("/");
  for (const pattern of patterns) {
    const params = match(pattern.segments, segments);
    if (params) {
      return { entry: pattern.entry, params };
    }
  }
  return {};
}

// The map entry an old admin path matches, if any.
export function adminRedirectEntry(path) {
  return findEntry(path).entry ?? null;
}

// The URL an old admin URL (path and query string) now opens, if any.
export function adminRedirectTarget(url) {
  const [rawPath, queryString] = url.split("?");
  const { entry, params } = findEntry(rawPath);
  return entry ? build(entry, params, queryString) : null;
}
