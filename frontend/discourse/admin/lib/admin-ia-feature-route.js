// Spike: today's admin routes → the feature tab that owns them, for the
// `admin_new_navigation` upcoming change. Detail pages reached from an
// embedded tab (user, badge, theme, API key…) keep today's routes and
// templates; with the change on, their URLs read as children of the tab
// (`featureDetailUrl` / `legacyDetailUrl`).
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";

function routeInfos(routeInfo) {
  const infos = [];
  for (let route = routeInfo; route; route = route.parent) {
    infos.push(route);
  }
  return infos;
}

function eachTab(sections, callback) {
  for (const section of sections) {
    for (const item of section.items) {
      for (const tab of item.tabs ?? []) {
        const result = callback(section, item, tab);
        if (result) {
          return result;
        }
      }
    }
  }
}

// A tab with route models (a report, a watched words action) owns only the
// page for those models.
function owns(tab, route) {
  if (tab.covers?.includes(route.name)) {
    return true;
  }
  return (
    tab.route === route.name &&
    (!tab.routeModels ||
      tab.routeModels.join("/") === Object.values(route.params ?? {}).join("/"))
  );
}

export function featureTabUrl({ section, item, tab }) {
  return `/admin/features/${section.id}/${item.id}/${tab.id}`;
}

// The feature tab whose page (or one of its parents) is the given route.
export function featureTabForRoute(routeInfo, sections = adminIaSections()) {
  for (const route of routeInfos(routeInfo)) {
    const found = eachTab(
      sections,
      (section, item, tab) => owns(tab, route) && { section, item, tab }
    );
    if (found) {
      return found;
    }
  }
}

function isTabPage(tab, routeInfo) {
  const name = routeInfo.name.replace(/\.index$/, "");
  if (tab.route !== name && tab.route !== routeInfo.name) {
    return false;
  }
  const values = Object.values(routeInfo.params ?? {});
  return (tab.routeModels ?? []).join("/") === values.join("/");
}

// Where today's URL should go when the change is on: the feature tab that
// embeds exactly this page. Detail pages and filtered views (query params)
// stay where they are.
export function embeddedTabUrl(routeInfo, sections = adminIaSections()) {
  const filtered = Object.values(routeInfo?.queryParams ?? {}).some(
    (value) => value !== null && value !== undefined
  );
  if (!routeInfo || filtered) {
    return;
  }
  return eachTab(
    sections,
    (section, item, tab) =>
      !item.shortcut &&
      adminIaForm(item, tab)?.embedsPage &&
      isTabPage(tab, routeInfo) &&
      featureTabUrl({ section, item, tab })
  );
}

// Detail/new/edit pages of embedded tabs: today's URL prefix and the routes
// under it that read as children of the tab.
export const FEATURE_DETAIL_PAGES = [
  { tab: "users/all-users", prefix: "/admin/users", routes: ["adminUser"] },
  {
    tab: "themes-and-components/themes",
    prefix: "/admin/customize/themes",
    routes: ["adminCustomizeThemes.show", "adminCustomizeThemes.edit"],
  },
  {
    tab: "themes-and-components/components",
    prefix: "/admin/customize/components",
    routes: ["adminCustomizeThemes.show", "adminCustomizeThemes.edit"],
  },
  {
    tab: "badges/badges",
    prefix: "/admin/badges",
    routes: ["adminBadges.show", "adminBadges.award"],
  },
  {
    tab: "api-keys/api-keys",
    prefix: "/admin/api/keys",
    routes: ["adminApiKeys.show", "adminApiKeys.new"],
  },
  {
    tab: "webhooks/settings",
    prefix: "/admin/api/web_hooks",
    routes: ["adminWebHooks.show", "adminWebHooks.edit", "adminWebHooks.new"],
  },
  {
    tab: "moderation/flags",
    prefix: "/admin/config/flags",
    routes: ["adminConfig.flags.new", "adminConfig.flags.edit"],
  },
  {
    tab: "email-settings/templates",
    prefix: "/admin/email/templates",
    routes: ["adminEmailTemplates.edit"],
  },
  {
    tab: "logs-and-screening/search-logs",
    prefix: "/admin/logs/search_logs",
    routes: ["adminSearchLogs.term"],
  },
  {
    tab: "emoji-and-reactions/emoji",
    prefix: "/admin/config/emoji",
    routes: ["adminEmojis.new", "adminEmojis.import"],
  },
];

const FEATURE_DETAIL_PATH =
  /^\/admin\/features\/([^/]+)\/([^/]+)\/([^/]+)(\/.+)$/;

function splitQuery(url) {
  const index = url.indexOf("?");
  return index === -1 ? [url, ""] : [url.slice(0, index), url.slice(index)];
}

function findTab(sections, key) {
  return eachTab(
    sections,
    (section, item, tab) =>
      `${item.id}/${tab.id}` === key && { section, item, tab }
  );
}

// Today's URL of a detail page → its URL under the feature tab, e.g.
// /admin/users/1/sam → /admin/features/<section>/users/all-users/1/sam.
// `recognize` is the router's; anything else is returned unchanged.
export function featureDetailUrl(url, recognize, sections = adminIaSections()) {
  const [path, query] = splitQuery(url);
  const page = FEATURE_DETAIL_PAGES.find(({ prefix }) =>
    path.startsWith(`${prefix}/`)
  );
  const found = page && findTab(sections, page.tab);
  if (!found) {
    return url;
  }
  const names = routeInfos(recognize(path)).map(({ name }) => name);
  if (!names.some((name) => page.routes.includes(name))) {
    return url;
  }
  return featureTabUrl(found) + path.slice(page.prefix.length) + query;
}

// The reverse: a detail URL under a feature tab → today's URL.
export function legacyDetailUrl(url, sections = adminIaSections()) {
  const [path, query] = splitQuery(url);
  const [, sectionId, itemId, tabId, rest] =
    path.match(FEATURE_DETAIL_PATH) ?? [];
  const page = FEATURE_DETAIL_PAGES.find(
    ({ tab }) => tab === `${itemId}/${tabId}`
  );
  if (!page || findTab(sections, page.tab)?.section.id !== sectionId) {
    return url;
  }
  return page.prefix + rest + query;
}
