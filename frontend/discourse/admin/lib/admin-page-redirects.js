import { showsInPlace } from "discourse/admin/lib/admin-ia-destination";
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";
import { findAdminIaItem } from "discourse/admin/lib/admin-ia-registry";
import {
  adminRedirectEntry,
  adminRedirectTarget,
} from "discourse/admin/lib/admin-redirects";
import { withoutPrefix } from "discourse/lib/get-url";

const TAB_PATH = /^\/admin\/features\/([^/]+)\/([^/]+)\/([^/]+)$/;
const ALL_SETTINGS = "/admin/all-settings";

// Where an old admin URL opens while the new navigation is on, as
// AdminRedirects.page_target_for has it on the server: the feature tab the
// map names, only while that tab shows its settings or a page in place, or
// All settings for the site settings pages. Other tabs open today's page
// (following them would bounce back), detail pages under tabs have no route
// yet, a target whose query the tab doesn't read would lose the old page's
// filter, and the admin search page waits for its own replacement. An old URL
// another route captures (a dynamic segment) is left to that route the same
// way: only a registered tab that shows in place is followed.
export function adminPageRedirectTarget(url, user) {
  const entry = adminRedirectEntry(url.split("?")[0]);
  if (!entry) {
    return null;
  }
  const target = adminRedirectTarget(url);
  const targetPath = target.split("?")[0];
  if (targetPath === ALL_SETTINGS) {
    return entry.from.startsWith("/admin/site_settings") ? target : null;
  }
  const [, sectionId, itemId, tabId] = targetPath.match(TAB_PATH) ?? [];
  if (!tabId) {
    return null;
  }
  const item = findAdminIaItem(sectionId, itemId, user);
  const tab = item?.tabs.find((t) => t.id === tabId);
  if (!tab || !showsInPlace(item, tab)) {
    return null;
  }
  const read = adminIaForm(item, tab)?.queryParams ?? [];
  const added = new URLSearchParams(entry.to.split("?")[1] ?? "").keys();
  return [...added].every((name) => read.includes(name)) ? target : null;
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
