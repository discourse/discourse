import { tabNameInFeature } from "discourse/admin/lib/admin-ia-breadcrumbs";
import {
  featureTabForRoute,
  routeInfos,
} from "discourse/admin/lib/admin-ia-feature-route";
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
import { ajax } from "discourse/lib/ajax";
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

let reportTitles;

// From the reports list (one request per session), not the report itself,
// which can be slow to compute.
async function reportTitle({ type }) {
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
  "admin.schema": ({ setting }) => setting.humanized_name,
  adminApiKey: (key) => key.description,
  adminEmbeddingHost: (host) => host.host,
  adminMcpAccessEdit: ({ access_rule }) => access_rule?.group_name,
  adminMcpClient: ({ client }) => client?.name,
  adminMcpClientEdit: ({ client }) => client?.name,
  adminPermalink: (permalink) => permalink.url,
  adminReport: reportTitle,
  "adminSearchLogs.term": (_, { queryParams }) => queryParams.term,
  adminSiteTextEdit: (text) => text.id,
  adminWebHook: webHookTitle,
  adminWebHookEdit: webHookTitle,
};

// The server takes titles up to 200 characters, the feature's name included.
const MAX_DETAIL_LENGTH = 100;

// A detail page's own name, not the plugin's: routes without a model of their
// own have their parent's.
async function detailTitle(routeInfo) {
  const routes = routeInfos(routeInfo);
  const plugin = routes.find(
    ({ name }) => name === "adminPlugins.show"
  )?.attributes;
  for (const route of routes) {
    const model = route.attributes;
    const name =
      model &&
      model !== plugin &&
      ((await DETAIL_TITLES[route.name]?.(model, route)) ||
        model.display_name ||
        model.name ||
        model.title ||
        model.username);
    if (typeof name === "string" && name) {
      return name.slice(0, MAX_DETAIL_LENGTH);
    }
  }
}

/**
 * The current admin page as a favorite. Pages the new navigation doesn't know
 * about are named from the document title.
 *
 * @param {Object} router - the router service
 * @returns {Promise<{url: string, title: string, icon: string}>}
 */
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

// A section's own overview is only named within it: "AI › Overview".
function featureTitle(section, item) {
  return item.id === `${section.id}-overview`
    ? `${section.name} › ${item.name}`
    : item.name;
}

// "{Feature} › {tab}", or just the feature when that says it all: its only
// tab, or one with the same name (Badges).
function tabTitle(section, item, tab) {
  const title = featureTitle(section, item);
  const name = tab && tabNameInFeature(item, tab);
  return name ? `${title} › ${name}` : title;
}

/**
 * A title and icon for an admin page, for its history: "{Feature} › {tab}"
 * for a tab, "{Feature} › {name}" for a page under it (a badge, a user).
 *
 * @param {Object} routeInfo - the page's route
 * @returns {Promise<{title: string, icon: string}|undefined>} undefined for
 *   pages the new navigation doesn't know about
 */
export async function pageForRoute(routeInfo) {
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
    return { title: tabTitle(section, item, tab), icon: item.icon };
  }

  const found = featureTabForRoute(routeInfo);
  if (found) {
    const { section: home, item, tab } = found;
    if (!isOwnPage(found, routeInfo)) {
      const detail = await detailTitle(routeInfo);
      return {
        title: detail
          ? `${featureTitle(home, item)} › ${detail}`
          : tabTitle(home, item, tab),
        icon: item.icon,
      };
    }
    return { title: tabTitle(home, item, tab), icon: item.icon };
  }
}
