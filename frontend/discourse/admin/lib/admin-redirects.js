// Old admin URLs and where their pages live now (lib/admin_redirects.rb on
// the server, which answers page loads with a permanent redirect). The app
// uses the same entries for links to old URLs it follows in place: core's
// from config/admin_redirects.yml, plugins' from the `redirects` of their
// config/admin_features.yml, both sent with the admin navigation.
import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";
import PreloadStore from "discourse/lib/preload-store";

let exact;
let patterns;
let loadedFrom;

export function adminRedirectEntries() {
  return [
    ...(PreloadStore.get("adminIa")?.redirects ?? []),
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
  // Rebuilt when the admin navigation's data arrives or changes.
  const source = PreloadStore.get("adminIa");
  if (exact && loadedFrom === source) {
    return;
  }
  loadedFrom = source;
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

// The URL an old admin URL (path and query string) now opens, if any.
export function adminRedirectTarget(url) {
  load();
  const [rawPath, queryString] = url.split("?");
  const path = normalize(rawPath);
  let entry = exact.get(path);
  let params = {};
  if (!entry) {
    const segments = path.split("/");
    for (const pattern of patterns) {
      params = match(pattern.segments, segments);
      if (params) {
        entry = pattern.entry;
        break;
      }
    }
  }
  return entry ? build(entry, params, queryString) : null;
}

/**
 * Where a feature URL from before features dropped their section segment
 * (/admin/features/:section/:item/...) goes: the same page without the
 * section, query string included, or for a feature that's gone, the redirect
 * map's target.
 *
 * @param {string} url
 * @param {string} sectionId the old URL's first segment
 * @param {string} itemId the old URL's second segment
 * @param {Object} user
 * @returns {string|undefined}
 */
export function movedFeatureTarget(url, sectionId, itemId, user) {
  return findAdminIaFeature(itemId, user)
    ? url.replace(`/admin/features/${sectionId}/`, "/admin/features/")
    : adminRedirectTarget(url);
}
