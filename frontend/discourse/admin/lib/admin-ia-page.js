import { featureTabForRoute } from "discourse/admin/lib/admin-ia-feature-route";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { findFeatureIn } from "discourse/lib/admin-ia-sections";
import { ajax } from "discourse/lib/ajax";
import { i18n } from "discourse-i18n";

const PAGES = {
  adminAllSettings: "admin.new_navigation.all_settings.title",
  "admin.dashboard": "admin.new_navigation.home.title",
  adminDashboard: "admin.config.dashboard.title",
  adminHistory: "admin.new_navigation.recent_activity.title",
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

// Only the host, as the rest of a webhook's address can hold a secret.
const webHookTitle = ({ payload_url }) =>
  payload_url?.match(/^https?:\/\/(?:[^/?#]*@)?([^/?#]+)/i)?.[1];

// What names the pages of things that have no name themselves.
const DETAIL_TITLES = {
  adminApiKey: (key) => key.description,
  adminEmbeddingHost: (host) => host.host,
  adminMcpAccessEdit: ({ access_rule }) => access_rule?.group_name,
  adminMcpClient: ({ client }) => client?.name,
  adminMcpClientEdit: ({ client }) => client?.name,
  adminPermalink: (permalink) => permalink.url,
  adminReport: ({ type }) => reportTitle(type),
  adminSiteTextEdit: (text) => text.id,
  adminWebHook: webHookTitle,
  adminWebHookEdit: webHookTitle,
};

// The server takes titles up to 200 characters, the feature's name included.
const MAX_DETAIL_LENGTH = 100;

// A detail page's own name.
async function detailTitle(routeInfo) {
  for (let route = routeInfo; route; route = route.parent) {
    const model = route.attributes;
    const name =
      model &&
      ((await DETAIL_TITLES[route.name]?.(model)) ||
        model.name ||
        model.title ||
        model.username);
    if (typeof name === "string" && name) {
      return name.slice(0, MAX_DETAIL_LENGTH);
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

// "{Feature} › {tab}", or just the feature when that says it all: its only tab,
// or one with the same name (Logo).
function tabTitle(item, tab) {
  return tab && item.tabs.length > 1 && tab.name !== item.name
    ? `${item.name} › ${tab.name}`
    : item.name;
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
    return { title: tabTitle(feature, tab), icon: feature.icon };
  }

  const found = featureTabForRoute(routeInfo);
  if (found) {
    const { item, tab } = found;
    if (!isOwnPage(found, routeInfo)) {
      const detail = await detailTitle(routeInfo);
      return {
        title: detail ? `${item.name} › ${detail}` : tabTitle(item, tab),
        icon: item.icon,
      };
    }
    return { title: tabTitle(item, tab), icon: item.icon };
  }
}
