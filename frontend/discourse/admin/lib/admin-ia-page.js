import { tabNameInFeature } from "discourse/admin/lib/admin-ia-breadcrumbs";
import { featureTabForRoute } from "discourse/admin/lib/admin-ia-feature-route";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { i18n } from "discourse-i18n";

const PAGES = {
  adminAllSettings: "admin.new_navigation.all_settings.title",
  adminDashboard: "admin.config.dashboard.title",
  adminHistory: "admin.new_navigation.history.title",
  adminRecentChanges: "admin.new_navigation.recent_changes.title",
};

function params(routeInfo) {
  let all = {};
  for (let route = routeInfo; route; route = route.parent) {
    all = { ...route.params, ...all };
  }
  return all;
}

// A detail page's own name: its model's name.
function detailTitle(routeInfo) {
  for (let route = routeInfo; route; route = route.parent) {
    const model = route.attributes;
    const name = model?.name || model?.title || model?.username;
    if (typeof name === "string" && name) {
      return name;
    }
  }
}

/**
 * The current admin page as a favorite. Pages the new navigation doesn't know
 * about are named from the document title.
 *
 * @param {Object} router - the router service
 * @returns {{url: string, title: string, icon: string}}
 */
export function currentAdminPage(router) {
  const page = pageForRoute(router.currentRoute) ?? {
    title: document.title.split(" - ")[0],
    icon: "link",
  };
  return { ...page, url: router.currentURL };
}

function isOwnPage(found, routeInfo) {
  return (
    !found.detail &&
    (found.route === routeInfo ||
      (routeInfo.name.endsWith(".index") && found.route === routeInfo.parent))
  );
}

// "{Feature} › {tab}", or just the feature when that says it all: its only
// tab, or one with the same name (Badges).
function tabTitle(item, tab) {
  const name = tab && tabNameInFeature(item, tab);
  return name ? `${item.name} › ${name}` : item.name;
}

/**
 * A title and icon for an admin page, for its history: "{Feature} › {tab}"
 * for a tab, "{Feature} › {name}" for a page under it (a badge, a user).
 *
 * @param {Object} routeInfo - the page's route
 * @returns {{title: string, icon: string}|undefined} undefined for pages the
 *   new navigation doesn't know about
 */
export function pageForRoute(routeInfo) {
  if (!routeInfo) {
    return;
  }

  if (PAGES[routeInfo.name]) {
    return { title: i18n(PAGES[routeInfo.name]), icon: "house" };
  }

  const { section_id, item_id, tab_id } = params(routeInfo);
  const section = adminIaSections().find((s) => s.id === section_id);
  if (section) {
    const item = section.items.find((i) => i.id === item_id && !i.shortcut);
    const tab = item?.tabs.find((t) => t.id === tab_id);
    if (!item) {
      return { title: section.name, icon: section.icon };
    }
    return { title: tabTitle(item, tab), icon: item.icon };
  }

  const found = featureTabForRoute(routeInfo);
  if (found) {
    const { item, tab } = found;
    if (!isOwnPage(found, routeInfo)) {
      const detail = detailTitle(routeInfo);
      return {
        title: detail ? `${item.name} › ${detail}` : item.name,
        icon: item.icon,
      };
    }
    return { title: tabTitle(item, tab), icon: item.icon };
  }
}
