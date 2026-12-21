import { firstTab } from "discourse/admin/lib/admin-ia-destination";
import { featureTabForRoute } from "discourse/admin/lib/admin-ia-feature-route";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { findFeatureIn } from "discourse/lib/admin-ia-sections";
import { ajax } from "discourse/lib/ajax";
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

let reportTitles;

// Report titles come from the reports list (one request per session), not
// the report itself, which can be slow to compute.
async function reportTitle(type) {
  reportTitles ??= ajax("/admin/reports").then(
    ({ reports }) => new Map(reports.map((r) => [r.type, r.title])),
    () => (reportTitles = null)
  );
  return (await reportTitles)?.get(type);
}

// For testing.
export function resetReportTitles() {
  reportTitles = null;
}

const DETAIL_TITLES = {
  adminReport: (route) => reportTitle(route.params.type),
};

// A detail page's own name: its report's title, or its model's name.
async function detailTitle(routeInfo) {
  for (let route = routeInfo; route; route = route.parent) {
    const title = await DETAIL_TITLES[route.name]?.(route);
    if (title) {
      return title;
    }
    const model = route.attributes;
    const name = model?.name || model?.title || model?.username;
    if (typeof name === "string" && name) {
      return name;
    }
  }
}

// Spike: the current admin page as a favorite. Pages the IA doesn't know
// about are named from the document title.
export async function currentAdminPage(router) {
  const url = router.currentURL;
  const page = (await pageForRoute(router.currentRoute)) ?? {
    title: document.title.split(" - ")[0],
    icon: "link",
  };
  return { ...page, url };
}

function isOwnPage(found, routeInfo) {
  return (
    !found.detail &&
    (found.route === routeInfo ||
      (routeInfo.name.endsWith(".index") && found.route === routeInfo.parent))
  );
}

// Spike: a title and icon for the current admin page, for history and
// favorites: "{Feature} › {tab}" for a tab, "{Feature} › {name}" for a page
// under it (a report, a badge, a user). Pages the IA doesn't know about
// return undefined.
export async function pageForRoute(routeInfo) {
  if (!routeInfo) {
    return;
  }

  if (PAGES[routeInfo.name]) {
    return { title: i18n(PAGES[routeInfo.name]), icon: "house" };
  }

  // A feature, or a section's page of cards.
  const { item_id, tab_id } = params(routeInfo);
  const sections = adminIaSections();
  const feature = findFeatureIn(sections, item_id)?.item;
  const section = !feature && sections.find((s) => s.id === item_id);
  if (section) {
    return { title: section.name, icon: section.icon };
  }
  if (feature) {
    const tab = feature.tabs.find((t) => t.id === tab_id);
    const title =
      tab && feature.tabs.length > 1
        ? `${feature.name} › ${tab.name}`
        : feature.name;
    return { title, icon: feature.icon };
  }

  const found = featureTabForRoute(routeInfo);
  if (found) {
    const { item, tab } = found;
    if (!isOwnPage(found, routeInfo)) {
      const detail = await detailTitle(routeInfo);
      return {
        title: detail ? `${item.name} › ${detail}` : item.name,
        icon: item.icon,
      };
    }
    const title =
      item.tabs.length > 1 ? `${item.name} › ${tab.name}` : item.name;
    return { title, icon: item.icon };
  }
}

// The current page's URLs a favorite can be saved under: its own, and its
// feature's when it's the tab the feature opens on (a starred Review is
// /admin/features/review, which lands on its Queue tab).
export function favoriteUrls(router) {
  const routeInfo = router.currentRoute;
  const urls = [router.currentURL];
  if (!routeInfo) {
    return urls;
  }

  const { item_id, tab_id } = params(routeInfo);
  const feature = findFeatureIn(adminIaSections(), item_id)?.item;
  const found = !feature && featureTabForRoute(routeInfo);
  const item = feature || (found && isOwnPage(found, routeInfo) && found.item);
  const tab = feature ? feature.tabs.find((t) => t.id === tab_id) : found?.tab;
  if (item && tab && tab === firstTab(item)) {
    urls.push(`/admin/features/${item.id}`);
  }
  return urls;
}
