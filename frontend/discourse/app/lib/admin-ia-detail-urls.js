// Spike: detail pages reached from an embedded tab (user, badge, theme, API
// key…) keep today's routes and templates; with `admin_new_navigation` on,
// their URLs read as children of the tab. This runs on every page (the URL
// location), so it reads the small nav sections rather than the admin
// registry, which lives in the lazily loaded admin bundle.
import { ADMIN_IA_NAV_SECTIONS } from "discourse/lib/admin-ia-sections";

// Today's URL prefix of each embedded tab's detail/new/edit pages and the
// routes under it that read as children of the tab.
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
    tab: "tracking-and-seo/permalinks",
    prefix: "/admin/config/permalinks",
    routes: ["adminPermalinks.new", "adminPermalinks.edit"],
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

function sectionOf(itemId) {
  return ADMIN_IA_NAV_SECTIONS.find((section) =>
    section.items.some((item) => item.id === itemId)
  )?.id;
}

function tabUrl(page) {
  const section = sectionOf(page.tab.split("/")[0]);
  return section && `/admin/features/${section}/${page.tab}`;
}

function routeNames(routeInfo) {
  const names = [];
  for (let route = routeInfo; route; route = route.parent) {
    names.push(route.name);
  }
  return names;
}

// Today's URL of a detail page → its URL under the feature tab, e.g.
// /admin/users/1/sam → /admin/features/people/users/all-users/1/sam.
// `recognize` is the router's; anything else is returned unchanged.
export function featureDetailUrl(url, recognize) {
  const [path, query] = splitQuery(url);
  const page = FEATURE_DETAIL_PAGES.find(({ prefix }) =>
    path.startsWith(`${prefix}/`)
  );
  const base = page && tabUrl(page);
  if (
    !base ||
    !routeNames(recognize(path)).some((name) => page.routes.includes(name))
  ) {
    return url;
  }
  return base + path.slice(page.prefix.length) + query;
}

// The reverse: a detail URL under a feature tab → today's URL.
export function legacyDetailUrl(url) {
  const [path, query] = splitQuery(url);
  const [, sectionId, itemId, tabId, rest] =
    path.match(FEATURE_DETAIL_PATH) ?? [];
  const page = FEATURE_DETAIL_PAGES.find(
    ({ tab }) => tab === `${itemId}/${tabId}`
  );
  if (!page || sectionOf(itemId) !== sectionId) {
    return url;
  }
  return page.prefix + rest + query;
}
