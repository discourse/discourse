// The favorite the sidebar highlights: the one the current page is, or is
// within. Several can be, so the most specific wins.
import {
  featurePageOf,
  featurePath,
} from "discourse/admin/lib/admin-ia-feature-route";
import { adminIaGroups } from "discourse/admin/lib/admin-ia-groups";
import { findAdminIaFeature } from "discourse/admin/lib/admin-ia-registry";
import { adminIaHiddenItems } from "discourse/admin/lib/admin-ia-sections";
import getURL from "discourse/lib/get-url";

const SCOPES = {
  url: 6,
  under: 5,
  tab: 4,
  feature: 3,
  section: 2,
  group: 1,
};

function parse(url) {
  const { pathname, searchParams } = new URL(url, window.location.origin);
  return { path: pathname.replace(/\/$/, ""), params: [...searchParams] };
}

const includesParams = (url, params) =>
  params.every(([key, value]) =>
    url.params.some(([k, v]) => k === key && v === value)
  );

// A favorite named after its feature (Reports, on its first tab) stands for
// all of it; "Chat › Channels" is only that tab.
function isWholeFeature(favorite, path, page) {
  if (!page.tabId || path === featurePath(page.itemId)) {
    return true;
  }
  const item = findAdminIaFeature(page.itemId);
  return (
    Boolean(item) &&
    !page.detail &&
    (item.tabs.length === 1 || favorite.title === item.name)
  );
}

// How closely `favorite` holds the current page, or undefined.
function scopeOf(favorite, current, router) {
  const url = parse(favorite.url);
  if (url.path === current.url.path) {
    return includesParams(current.url, url.params) ? SCOPES.url : undefined;
  }
  // A filtered view is only itself.
  if (url.params.length) {
    return;
  }

  const route = router.recognize(getURL(favorite.url));
  const page = route && featurePageOf(route);
  if (page) {
    if (page.itemId !== current.page?.itemId) {
      return;
    }
    if (page.tabId && page.tabId === current.page.tabId) {
      if (current.url.path.startsWith(`${url.path}/`)) {
        return SCOPES.under;
      }
      if (!page.detail) {
        return SCOPES.tab;
      }
    }
    return isWholeFeature(favorite, url.path, page)
      ? SCOPES.feature
      : undefined;
  }

  // A page of cards: a group's (Community) or one of its sections' (Moderation).
  const [, id] = url.path.match(/^\/admin\/features\/([^/]+)$/) ?? [];
  if (!id || adminIaHiddenItems().includes(current.page?.itemId)) {
    return;
  }
  if (id === current.sectionId) {
    return SCOPES.section;
  }
  const group = adminIaGroups().find((g) => g.id === id);
  return group?.entries.some((entry) => entry.section === current.sectionId)
    ? SCOPES.group
    : undefined;
}

/**
 * The URL of the favorite to highlight, if the current page is in one.
 *
 * @param {Array<{url: string, title: string}>} favorites
 * @param {Object} router
 * @param {string} sectionId - The section that owns the current page.
 * @returns {string|undefined}
 */
export function activeFavoriteUrl(favorites, router, sectionId) {
  if (!favorites.length || !router.currentURL || !router.currentRoute) {
    return;
  }
  const current = {
    url: parse(router.currentURL),
    page: featurePageOf(router.currentRoute),
    sectionId,
  };

  let best;
  for (const favorite of favorites) {
    const scope = scopeOf(favorite, current, router);
    // Within a scope, the longer URL is the more specific one.
    if (
      scope &&
      (!best ||
        scope > best.scope ||
        (scope === best.scope && favorite.url.length > best.url.length))
    ) {
      best = { scope, url: favorite.url };
    }
  }
  return best?.url;
}
