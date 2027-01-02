import {
  featureTabForRoute,
  routeInfos,
} from "discourse/admin/lib/admin-ia-feature-route";
import {
  adminIaSections,
  featurePath,
} from "discourse/admin/lib/admin-ia-registry";
import { adminIaPages, findFeatureIn } from "discourse/lib/admin-ia-sections";
import { ajax } from "discourse/lib/ajax";
import { i18n } from "discourse-i18n";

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
  "admin.schema": ({ setting }) => setting.humanized_name,
  adminApiKey: (key) => key.description,
  adminEmbeddingHost: (host) => host.host,
  adminMcpAccessEdit: ({ access_rule }) => access_rule?.group_name,
  adminMcpClient: ({ client }) => client?.name,
  adminMcpClientEdit: ({ client }) => client?.name,
  adminPermalink: (permalink) => permalink.url,
  adminReport: ({ type }) => reportTitle(type),
  "adminSearchLogs.term": (_, { queryParams }) => queryParams.term,
  adminSiteTextEdit: (text) => text.id,
  adminUser: (user) => user.username,
  "adminUser.index": (user) => user.username,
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
      return Array.from(name).slice(0, MAX_DETAIL_LENGTH).join("");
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

// A section's own overview is only named within it: "AI › Overview".
function featureTitle(section, item) {
  return item.id === `${section.id}-overview`
    ? featurePath(section.name, item)
    : item.name;
}

// "{Feature} › {tab}", or just the feature when that says it all: its only tab,
// or one with the same name (Logo).
function tabTitle(section, item, tab, detail) {
  const title = featureTitle(section, item);
  if (detail) {
    return `${title} › ${detail}`;
  }
  return tab && item.tabs.length > 1 && tab.name !== item.name
    ? `${title} › ${tab.name}`
    : title;
}

function pageLocation(routeInfo, sections) {
  const standalone = adminIaPages().find(
    (page) => page.route === routeInfo.name
  );
  if (standalone) {
    return { page: { ...standalone, name: i18n(standalone.nameKey) } };
  }

  const { item_id, tab_id } = params(routeInfo);
  const feature = findFeatureIn(sections, item_id);
  if (feature) {
    const tab = feature.item.tabs.find((t) => t.id === tab_id);
    return { ...feature, tab, route: routeInfo };
  }
  const section = sections.find((s) => s.id === item_id);
  return section ? { page: section } : featureTabForRoute(routeInfo, sections);
}

export function historyPageForRoute(routeInfo, sections) {
  const found = pageLocation(routeInfo, sections);
  if (!found) {
    return;
  }
  const { page, item, tab } = found;
  if (page) {
    return { i18nKey: page.nameKey, icon: page.icon };
  }
  // Generated Advanced tabs have no entry in the feature registry.
  const result = {
    i18nKey: tab?.nameKey ?? item.nameKey,
    icon: item.icon,
  };
  if (!isOwnPage(found, routeInfo)) {
    result.dynamicTitle = detailTitle(routeInfo);
  }
  return result;
}

export function historyPageTitles(sections) {
  const titles = new Map(
    adminIaPages().map(({ nameKey }) => [nameKey, () => i18n(nameKey)])
  );
  for (const section of sections) {
    titles.set(section.nameKey, () => section.name);
    for (const item of section.items) {
      if (item.shortcut) {
        continue;
      }
      titles.set(item.nameKey, (detail) =>
        tabTitle(section, item, undefined, detail)
      );
      for (const tab of item.tabs) {
        if (tab.nameKey) {
          titles.set(tab.nameKey, (detail) =>
            tabTitle(section, item, tab, detail)
          );
        }
      }
    }
  }
  return titles;
}

export async function pageForRoute(routeInfo) {
  if (!routeInfo) {
    return;
  }
  const found = pageLocation(routeInfo, adminIaSections());
  if (!found) {
    return;
  }
  const { page, section, item, tab } = found;
  if (page) {
    return { title: page.name, icon: page.icon };
  }
  const detail = !isOwnPage(found, routeInfo) && (await detailTitle(routeInfo));
  return {
    title: tabTitle(section, item, tab, detail),
    icon: item.icon,
  };
}
