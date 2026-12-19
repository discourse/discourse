// Today's admin routes → the feature tab that owns them, for the admin
// navigation.
import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";

function routeInfos(routeInfo) {
  const infos = [];
  for (let route = routeInfo; route; route = route.parent) {
    infos.push(route);
  }
  return infos;
}

function eachTab(sections, callback) {
  for (const section of sections) {
    for (const item of section.items) {
      for (const tab of item.tabs ?? []) {
        const result = callback(section, item, tab);
        if (result) {
          return result;
        }
      }
    }
  }
}

// A route's dynamic segments with its parents' (a plugin page's plugin id
// sits on adminPlugins.show), outermost first.
function allParams(route) {
  return routeInfos(route)
    .reverse()
    .flatMap((info) => Object.values(info.params ?? {}));
}

// A tab with route models (a report, a watched words action, a plugin's
// page) owns only the page for those models.
function owns(tab, route) {
  if (tab.covers?.includes(route.name) || isDetail(tab, route)) {
    return true;
  }
  return (
    (tab.route === route.name && !tab.routeModels) || ownsByModels(tab, route)
  );
}

function ownsByModels(tab, route) {
  return (
    !!tab.routeModels &&
    tab.route === route.name &&
    tab.routeModels.join("/") === allParams(route).join("/")
  );
}

function isDetail(tab, route) {
  return !!tab.details?.includes(route.name);
}

export function featureTabUrl({ section, item, tab }) {
  return `/admin/features/${section.id}/${item.id}/${tab.id}`;
}

// A plugin's own settings page (/admin/plugins/<id>/settings) no tab opens
// belongs to the plugin's feature: its Settings tab, or its first. A plugin
// with several features gets the first in the section holding most of them.
function pluginSettingsTab(route, sections) {
  const plugin = route.parent?.params?.plugin_id;
  if (route.name !== "adminPlugins.show.settings" || !plugin) {
    return;
  }
  const candidates = sections.flatMap((section) =>
    section.items.flatMap((item) => {
      const all = item.tabs ?? [];
      const tabs =
        item.plugin === plugin ? all : all.filter((t) => t.plugin === plugin);
      const tab = tabs.find((t) => t.id === "settings") ?? tabs[0];
      return tab ? [{ section, item, tab, route }] : [];
    })
  );
  const count = (section) =>
    candidates.filter((c) => c.section === section).length;
  return candidates.toSorted((a, b) => count(b.section) - count(a.section))[0];
}

// The feature tab whose page (or one of its parents) is the given route. A
// tab for the page's models (Sentiment's report) beats the tab the page is a
// detail of (Reports).
export function featureTabForRoute(routeInfo, sections = adminIaSections()) {
  for (const route of routeInfos(routeInfo)) {
    const found =
      eachTab(
        sections,
        (section, item, tab) =>
          ownsByModels(tab, route) && {
            section,
            item,
            tab,
            route,
            detail: false,
          }
      ) ??
      eachTab(
        sections,
        (section, item, tab) =>
          owns(tab, route) && {
            section,
            item,
            tab,
            route,
            detail: isDetail(tab, route),
          }
      );
    if (found) {
      return found;
    }
  }
  return pluginSettingsTab(routeInfo, sections);
}
