import { showsInPlace } from "discourse/admin/lib/admin-ia-destination";
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";
import {
  findAdminIaFeature,
  visibleAdminIaSections,
} from "discourse/admin/lib/admin-ia-registry";
import {
  adminRedirectEntry,
  adminRedirectTarget,
  allSettingsFor,
} from "discourse/admin/lib/admin-redirects";
import getURL, { withoutPrefix } from "discourse/lib/get-url";

// A feature tab's path and what's below it. Feature ids are unique, so the
// section segment isn't needed to find the tab.
const TAB_PATH = /^\/admin\/features\/[^/]+\/([^/]+)\/([^/]+)(\/.+)?$/;
const ALL_SETTINGS = "/admin/all-settings";
const PLUGIN_SETTINGS_PAGE = /^\/admin\/plugins\/([^/]+)\/settings$/;

// Where an old admin URL opens while the new navigation is on, as
// AdminRedirects.page_target_for has it on the server: the feature tab the
// map names, only while that tab shows its settings or a page in place, one
// of that tab's detail pages the router serves, All settings for the site
// settings pages and links to one setting, or a plugin's tab opening the page
// that edits the settings of the plugin's settings page. Other tabs open
// today's page (following them would bounce back), other detail pages under
// tabs have no route yet, a target whose query the tab doesn't read would
// lose the old page's filter, and the admin search page waits for its own
// replacement. An old URL another route captures (a dynamic segment) is left
// to that route the same way: only a registered tab that shows in place is
// followed. Without a `router`, detail pages are left alone.
export function adminPageRedirectTarget(url, user, router) {
  const [path, query] = url.split("?");
  const entry = adminRedirectEntry(path);
  if (!entry) {
    const filter = new URLSearchParams(query).get("filter");
    return filter && user?.admin && showsPluginSettings(path, user)
      ? allSettingsFor(filter)
      : null;
  }
  const target = adminRedirectTarget(url);
  const targetPath = target.split("?")[0];
  if (targetPath === ALL_SETTINGS) {
    return user?.admin &&
      (entry.settings || entry.from.startsWith("/admin/site_settings"))
      ? target
      : null;
  }
  const [, itemId, tabId, detail] = targetPath.match(TAB_PATH) ?? [];
  if (!tabId) {
    return null;
  }
  const item = findAdminIaFeature(itemId, user);
  const tab = item?.tabs.find((t) => t.id === tabId);
  if (!tab) {
    return null;
  }
  if (!showsInPlace(item, tab)) {
    return !detail && opensPluginSettingsPage(entry, tab) ? target : null;
  }
  if (detail && !servesDetail(router, tab, targetPath)) {
    return null;
  }
  const read = adminIaForm(item, tab)?.queryParams ?? [];
  const added = new URLSearchParams(entry.to.split("?")[1] ?? "").keys();
  return [...added].every((name) => read.includes(name)) ? target : null;
}

// Whether a URL is a page under a feature tab the user doesn't have (a new
// API key, for a moderator).
export function isUnderHiddenTab(url, user) {
  const [, itemId, tabId, detail] = url.split("?")[0].match(TAB_PATH) ?? [];
  return (
    Boolean(detail) &&
    !findAdminIaFeature(itemId, user)?.tabs.some((tab) => tab.id === tabId)
  );
}

// A plugin's settings page that shows in its feature, without a filter. A
// plugin with no feature keeps its page as it is, filter included.
function showsPluginSettings(path, user) {
  const [, plugin] = path.match(PLUGIN_SETTINGS_PAGE) ?? [];
  return (
    Boolean(plugin) &&
    visibleAdminIaSections(user).some(({ items }) =>
      items.some(
        (item) =>
          item.tabs?.length &&
          (item.plugin === plugin ||
            item.tabs.some((tab) => tab.plugin === plugin))
      )
    )
  );
}

// A plugin's settings page whose settings another of its pages edits (its
// `settings_page` tab, like Automation's list) opens that tab, which opens
// the page: a page other than the old one, so nothing bounces back.
function opensPluginSettingsPage(entry, tab) {
  const [, plugin] = entry.from.match(PLUGIN_SETTINGS_PAGE) ?? [];
  return (
    Boolean(plugin) &&
    tab.plugin === plugin &&
    Boolean(tab.settingsPage) &&
    Boolean(tab.route) &&
    tab.route !== "adminPlugins.show.settings"
  );
}

function servesDetail(router, tab, path) {
  const routeName = router?.recognize(getURL(path))?.name;
  return Boolean(routeName) && (tab.details ?? []).includes(routeName);
}

// The URL a transition opens: as visited, or built from a named transition's
// route, params and query params.
export function transitionUrl(router, transition) {
  if (transition.intent?.url) {
    return transition.intent.url;
  }
  const routeInfo = transition.to;
  if (!routeInfo) {
    return null;
  }
  const models = [];
  for (let info = routeInfo; info; info = info.parent) {
    models.unshift(...(info.paramNames ?? []).map((name) => info.params[name]));
  }
  try {
    return withoutPrefix(
      router.urlFor(routeInfo.name, ...models, {
        queryParams: routeInfo.queryParams ?? {},
      })
    );
  } catch {
    return null;
  }
}
