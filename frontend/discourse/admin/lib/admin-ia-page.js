import { featureTabForRoute } from "discourse/admin/lib/admin-ia-feature-route";
import {
  adminIaSections,
  featurePage,
} from "discourse/admin/lib/admin-ia-registry";
import { i18n } from "discourse-i18n";

const PAGES = {
  adminAllSettings: "admin.new_navigation.all_settings.title",
  "admin.dashboard": "admin.new_navigation.home.title",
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

// Spike: the current admin page as a favorite. Pages the IA doesn't know
// about are named from the document title.
export function currentAdminPage(router) {
  const page = pageForRoute(router.currentRoute) ?? {
    title: document.title.split(" - ")[0],
    icon: "link",
  };
  return { ...page, url: router.currentURL.replace(/#.*$/, "") };
}

// Spike: a title and icon for the current admin page, for history and
// favorites. Pages the IA doesn't know about return undefined.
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
    if (!item) {
      return { title: section.name, icon: section.icon };
    }
    const { listTabs, settingsTab } = featurePage(item);
    const tabs = [...listTabs, settingsTab].filter(Boolean);
    const tab = tabs.find((t) => t.id === tab_id);
    const title =
      tab && tabs.length > 1 ? `${item.name} › ${tab.name}` : item.name;
    return { title, icon: item.icon };
  }

  const found = featureTabForRoute(routeInfo);
  if (found) {
    const { item, tab } = found;
    const title =
      item.tabs.length > 1 ? `${item.name} › ${tab.name}` : item.name;
    return { title, icon: item.icon };
  }
}
