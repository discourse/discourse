// Spike: today's admin routes → the feature tab that owns them, for the
// admin navigation. A tab's detail pages (`details`) have URLs under the
// tab's; their breadcrumbs lead with the feature (AdminFeatureBreadcrumbs).
import { get } from "@ember/object";
import { adminIaForm, replacesPage } from "discourse/admin/lib/admin-ia-forms";
import {
  adminIaSections,
  findAdminIaFeature,
  tabSettings,
} from "discourse/admin/lib/admin-ia-registry";
import getURL from "discourse/lib/get-url";

const DETAIL_URL = /^\/admin\/features\/([^/?]+)\/([^/?]+)\/[^/?]/;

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

export function featureTabUrl({ item, tab }) {
  return `/admin/features/${item.id}/${tab.id}`;
}

// A plugin's own settings page (/admin/plugins/<id>/settings) no tab opens
// belongs to the plugin's feature: its Settings tab, its first tab with
// settings, or its first. A plugin with several features gets the one with a
// Settings tab, then the first in the section holding most of them.
// A plugin without a feature belongs to the tab holding its settings
// (`plugins`, e.g. Footnote on Composer › Formatting), as a page under that
// tab: the tab's own page is its list of settings.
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
      const tab =
        tabs.find((t) => t.id === "settings") ??
        tabs.find((t) => t.hasSettings) ??
        tabs[0];
      return tab ? [{ section, item, tab, route, detail: false }] : [];
    })
  );
  if (!candidates.length) {
    return eachTab(
      sections,
      (section, item, tab) =>
        tab.plugins?.includes(plugin) && {
          section,
          item,
          tab,
          route,
          detail: true,
        }
    );
  }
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

// The feature an admin page belongs to, wherever its tabs open.
export function featureIdForUrl(url, router) {
  const route = router.recognize(getURL(url));
  return (
    (route && featureTabForRoute(route)?.item.id) ??
    url.match(/^\/admin\/features\/([^/?]+)/)?.[1]
  );
}

// A page under a tab the user can't open (moderators' map leaves admins' tabs
// out).
export function isUnderHiddenTab(url, user) {
  const [, itemId, tabId] = url.match(DETAIL_URL) ?? [];
  const tabs = itemId && (findAdminIaFeature(itemId, user)?.item.tabs ?? []);
  return !!tabs && !tabs.some((tab) => tab.id === tabId);
}

function isTabPage(tab, routeInfo) {
  const name = routeInfo.name.replace(/\.index$/, "");
  if (tab.route !== name && tab.route !== routeInfo.name) {
    return false;
  }
  const values = Object.values(routeInfo.params ?? {});
  return (tab.routeModels ?? []).join("/") === values.join("/");
}

// Where today's URL should go when the change is on: the feature tab that
// embeds exactly this page. Detail pages and filtered views (query params)
// stay where they are.
export function embeddedTabUrl(routeInfo, sections = adminIaSections()) {
  const filtered = Object.values(routeInfo?.queryParams ?? {}).some(
    (value) => value !== null && value !== undefined
  );
  if (!routeInfo || filtered) {
    return;
  }
  return eachTab(sections, (section, item, tab) => {
    const form = !item.shortcut && adminIaForm(item, tab);
    if (!replacesPage(form)) {
      return;
    }
    const url = featureTabUrl({ section, item, tab });
    if (isTabPage(tab, routeInfo)) {
      return url;
    }
    const queryParams = form.pageRoutes?.[routeInfo.name]?.(routeInfo.params);
    if (queryParams) {
      const query = new URLSearchParams(queryParams).toString();
      return query ? `${url}?${query}` : url;
    }
  });
}
