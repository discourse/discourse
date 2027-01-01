// Today's admin routes → the feature tab that owns them, for the admin
// navigation, and the URLs of features and their tabs.
import { get } from "@ember/object";
import {
  adminIaSections,
  tabSettings,
} from "discourse/admin/lib/admin-ia-registry";
import { adminIaMapSections } from "discourse/admin/lib/admin-ia-sections";

export function routeInfos(routeInfo) {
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
  return !tab.detailsFor && !!tab.details?.includes(route.name);
}

// Two tabs can share their detail pages: a component's page is a theme's, and
// its model says which it is (`detailsFor: component`).
function isDetailByModel(tab, route, routeInfo) {
  return (
    !!tab.detailsFor &&
    tab.details.includes(route.name) &&
    routeInfos(routeInfo).some(({ attributes }) =>
      get(attributes?.model ?? attributes ?? {}, tab.detailsFor)
    )
  );
}

// The section a feature lives in, found from its id alone (feature ids are
// unique), or `fallback` when no section has it.
function sectionOf(itemId, fallback) {
  const has = (items) =>
    items.some((item) => item.id === itemId && !item.shortcut);
  const section = adminIaMapSections().find((s) => has(s.items));
  return section?.id ?? fallback;
}

// Today's feature URLs name the section too; this and featureRouteModels
// are the only places that build them.
function featureUrl(sectionId, itemId, tabId) {
  const path = `/admin/features/${sectionId}/${itemId}`;
  return tabId ? `${path}/${tabId}` : path;
}

/**
 * A feature's URL, or one of its tabs'. Null when no section has the
 * feature.
 *
 * @param {string} itemId
 * @param {string} [tabId]
 * @returns {string|null}
 */
export function featurePath(itemId, tabId) {
  const sectionId = sectionOf(itemId);
  return sectionId ? featureUrl(sectionId, itemId, tabId) : null;
}

// As featurePath, for a feature (and tab) found in `section`, which stands in
// for one no section has (a test's registry).
export function featureTabUrl({ section, item, tab }) {
  return featureUrl(sectionOf(item.id, section.id), item.id, tab?.id);
}

// The `adminFeatures.item` route's models for a feature; `sectionId` stands
// in as in featureTabUrl.
export function featureRouteModels(itemId, sectionId) {
  return [sectionOf(itemId, sectionId), itemId];
}

// A plugin's own settings page (/admin/plugins/<id>/settings) no tab opens
// belongs to the plugin's feature: its Settings tab, or its first. A plugin
// with several features gets the one with a Settings tab, then the first in
// the section holding most of them.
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
  const settingsTabs = candidates.filter((c) => c.tab.id === "settings");
  const best = settingsTabs.length ? settingsTabs : candidates;
  const count = (section) =>
    candidates.filter((c) => c.section === section).length;
  return best.toSorted((a, b) => count(b.section) - count(a.section))[0];
}

// The page that edits a setting made of objects (/admin/schema/<setting>) is a
// page under the tab with the setting.
function objectsSettingTab(route, sections) {
  const setting = route.name === "admin.schema" && route.params.setting_name;
  return (
    setting &&
    eachTab(
      sections,
      (section, item, tab) =>
        Object.values(tabSettings(item, tab)).flat().includes(setting) && {
          section,
          item,
          tab,
          route,
          detail: true,
        }
    )
  );
}

// The feature tab whose page (or one of its parents) is the given route. A
// tab for the page's models (Sentiment's report, a component) beats the tab
// the page is a detail of otherwise (Reports, Themes).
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
          isDetailByModel(tab, route, routeInfo) && {
            section,
            item,
            tab,
            route,
            detail: true,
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
  return (
    objectsSettingTab(routeInfo, sections) ||
    pluginSettingsTab(routeInfo, sections)
  );
}

/**
 * The feature and tab a route shows, wherever the tab's page is. `tabId` is
 * missing on a feature's own URL, and `detail` is set on a page under the tab
 * (a report, a user).
 *
 * @param {Object} routeInfo
 * @returns {{ itemId: string, tabId: string|undefined, detail: boolean }|undefined}
 */
export function featurePageOf(routeInfo) {
  if (routeInfo.name.startsWith("adminFeatures.item")) {
    const params = { ...routeInfo.parent?.params, ...routeInfo.params };
    return { itemId: params.item_id, tabId: params.tab_id, detail: false };
  }
  const found = featureTabForRoute(routeInfo);
  return (
    found && {
      itemId: found.item.id,
      tabId: found.tab.id,
      detail: Boolean(found.detail),
    }
  );
}
