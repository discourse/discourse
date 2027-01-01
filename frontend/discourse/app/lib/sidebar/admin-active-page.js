// Spike: which feature, tab and section of the admin navigation a route is on.
import { adminIaGroupOf } from "discourse/lib/admin-ia-groups";
import { adminIaNavSections } from "discourse/lib/admin-ia-plugin-features";
import {
  adminIaCoreSections,
  findFeatureIn,
  isOffSectionPage,
} from "discourse/lib/admin-ia-sections";

const itemRoutes = (item) =>
  item.routes ??
  (item.tabs ?? [])
    .flatMap((tab) => [tab.route, ...(tab.covers ?? [])])
    .filter(Boolean);

// On a features page, or the page that edits one of a feature's settings, the
// feature and its section, or the section (or group) whose page of cards it
// is: their ids don't clash.
function featuresPage(routeInfo) {
  for (let route = routeInfo; route; route = route.parent) {
    const id =
      route.name === "admin.schema"
        ? route.attributes?.featureId
        : route.name?.startsWith("adminFeatures.") && route.params?.item_id;
    if (id) {
      const feature = findFeatureIn(adminIaNavSections(), id);
      return feature
        ? { itemId: id, sectionId: feature.section.id }
        : { sectionId: id };
    }
  }
}

// The feature that owns the current page: the feature of a features page, or
// the one whose tabs show today's admin route.
export function activeItemId(routeInfo) {
  if (!routeInfo || routeInfo.name === "admin.dashboard") {
    return; // Home
  }
  const page = featuresPage(routeInfo);
  if (page) {
    return page.itemId;
  }
  const tabItem =
    routeInfo.name === "adminAllSettings" &&
    routeInfo.queryParams?.tab?.split("/")[0];
  if (tabItem) {
    return tabItem;
  }

  const items = adminIaNavSections()
    .flatMap((section) => section.items)
    .filter((item) => !item.shortcut);
  // A tab for this page's models (Sentiment analysis' report) wins over a
  // feature that only shares the route (Reports).
  for (let route = routeInfo; route; route = route.parent) {
    const item = items.find((i) =>
      [...(i.tabs ?? []), ...(i.routeTargets ?? [])].some(
        (tab) => tab.route && tab.routeModels && targets(tab, route)
      )
    );
    if (item) {
      return item.id;
    }
  }
  for (const name of routeNames(routeInfo)) {
    const item = items.find((i) => itemRoutes(i).includes(name));
    if (item) {
      return item.id;
    }
  }

  let plugin;
  for (let route = routeInfo; route && !plugin; route = route.parent) {
    plugin = route.name === "adminPlugins.show" && route.params?.plugin_id;
  }
  return plugin && items.find((item) => item.plugin === plugin)?.id;
}

// A route's dynamic segments with its parents', outermost first.
function routeParams(route) {
  const params = [];
  for (let info = route; info; info = info.parent) {
    params.unshift(...Object.values(info.params ?? {}));
  }
  return params;
}

const targets = (tab, route) =>
  tab.route === route.name &&
  tab.routeModels.join("/") === routeParams(route).join("/");

// The section with a tab that opens this page for these models; it wins
// over a section that only shares the route (Site › Search › AI search and
// AI › Summaries both open an AI module's editor).
function targetedSectionId(routeInfo) {
  for (let route = routeInfo; route; route = route.parent) {
    const section = adminIaNavSections().find((s) =>
      s.routeTargets?.some((tab) => targets(tab, route))
    );
    if (section) {
      return section.id;
    }
  }
}

function routeNames(routeInfo) {
  const names = [];
  for (let route = routeInfo; route; route = route.parent) {
    names.push(route.name);
  }
  return names;
}

// The section that owns the current page: the section of a features page, or
// the section whose items cover today's admin route.
export function activeSectionId(routeInfo) {
  if (routeInfo?.name === "admin.dashboard") {
    return; // Home
  }
  const page = featuresPage(routeInfo);
  if (page) {
    return page.sectionId;
  }

  // All settings filtered to a tab belongs to that tab's feature.
  const tabItem =
    routeInfo?.name === "adminAllSettings" &&
    routeInfo.queryParams?.tab?.split("/")[0];
  if (tabItem) {
    const feature = findFeatureIn(adminIaNavSections(), tabItem);
    if (feature) {
      return feature.section.id;
    }
  }

  const targeted = targetedSectionId(routeInfo);
  if (targeted) {
    return targeted;
  }

  for (const name of routeNames(routeInfo)) {
    const section = adminIaNavSections().find((s) => s.routes.includes(name));
    if (section) {
      return section.id;
    }
  }

  // Any other page of a plugin belongs to the section that places it most, its
  // own feature's first, or else to the one with the list of plugins.
  let plugin;
  for (let route = routeInfo; route && !plugin; route = route.parent) {
    plugin = route.name === "adminPlugins.show" && route.params?.plugin_id;
  }
  if (plugin) {
    const count = (s) => s.plugins.filter((id) => id === plugin).length;
    const owns = (s) => s.items.some((item) => item.plugin === plugin);
    const sections = adminIaNavSections();
    const placing = sections
      .filter((s) => count(s))
      .sort((a, b) => count(b) - count(a) || owns(b) - owns(a))[0];
    return (placing ?? findFeatureIn(sections, "plugins")?.section)?.id;
  }
}

// The sidebar's group that has the current page.
export function activeGroupId(routeInfo) {
  const sectionId =
    !isOffSectionPage(activeItemId(routeInfo)) && activeSectionId(routeInfo);
  return sectionId ? (adminIaGroupOf(sectionId)?.id ?? sectionId) : undefined;
}

// A route's own page or, on a tab's detail page (a badge, a report), the
// tab's: `{ itemId, tabId, detail }`.
export function activePage(routeInfo) {
  if (!routeInfo || routeInfo.name === "admin.dashboard") {
    return { detail: false }; // Home
  }
  for (let route = routeInfo; route; route = route.parent) {
    if (route.name?.startsWith("adminFeatures.") && route.params?.tab_id) {
      return {
        itemId: activeItemId(routeInfo),
        tabId: route.params.tab_id,
        detail: ![route.name, `${route.name}.index`].includes(routeInfo.name),
      };
    }
  }
  const items = adminIaCoreSections()
    .flatMap((section) => section.items)
    .filter((item) => !item.shortcut);
  const model = routeInfo?.attributes?.model ?? routeInfo?.attributes;
  const matchers = [
    (tab, route) => tab.route && tab.routeModels && targets(tab, route),
    (tab, route) =>
      tab.detailsFor &&
      tab.details.includes(route.name) &&
      model?.[tab.detailsFor],
    (tab, route) =>
      (tab.route === route.name && !tab.routeModels) ||
      tab.covers?.includes(route.name) ||
      (!tab.detailsFor && tab.details?.includes(route.name)),
  ];
  for (let route = routeInfo; route; route = route.parent) {
    for (const matches of matchers) {
      for (const item of items) {
        const tab = item.tabs.find((t) => matches(t, route));
        if (tab) {
          return {
            itemId: item.id,
            tabId: tab.id,
            detail: Boolean(tab.details?.includes(route.name)),
          };
        }
      }
    }
  }
  return { itemId: activeItemId(routeInfo), detail: false };
}
