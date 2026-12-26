// Spike: the favorite the sidebar highlights: the one the current page is, or
// is within. Several can be, so the most specific wins.
import { adminIaGroups } from "discourse/lib/admin-ia-groups";
import { localizeAdminIaItem } from "discourse/lib/admin-ia-i18n";
import {
  adminIaCoreSections,
  adminIaHiddenItems,
  findFeatureIn,
} from "discourse/lib/admin-ia-sections";
import getURL from "discourse/lib/get-url";
import {
  activePage,
  activeSectionId,
} from "discourse/lib/sidebar/admin-active-page";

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

// A favorite named after its feature (Dashboard, which opens Highlights)
// stands for all of it; "Chat › Channels" is only that tab.
function isWholeFeature(favorite, path, page) {
  const item = findFeatureIn(adminIaCoreSections(), page.itemId)?.item;
  return (
    Boolean(item) &&
    !page.detail &&
    (path === `/admin/features/${item.id}` ||
      item.tabs.length === 1 ||
      favorite.title === localizeAdminIaItem(item).name)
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
  if (!route) {
    return;
  }
  const page = activePage(route);
  if (page.itemId) {
    if (page.itemId !== current.page.itemId) {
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

  // A page of cards: a group's (Community) or one of its sections' (Branding).
  const [, id] = url.path.match(/^\/admin\/features\/([^/]+)$/) ?? [];
  if (!id || adminIaHiddenItems().includes(current.page.itemId)) {
    return;
  }
  const group = adminIaGroups().find((g) => g.id === id);
  if (group?.entries.some((entry) => entry.section === current.sectionId)) {
    return SCOPES.group;
  }
  return id === current.sectionId ? SCOPES.section : undefined;
}

export function activeFavoriteUrl(favorites, router) {
  if (!favorites.length || !router.currentURL) {
    return;
  }
  const current = {
    url: parse(router.currentURL),
    page: activePage(router.currentRoute),
    sectionId: activeSectionId(router.currentRoute),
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
