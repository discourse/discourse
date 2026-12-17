// Spike: today's admin routes → the feature tab that owns them, for the
// `admin_new_navigation` upcoming change. Detail pages reached from an
// embedded tab (user, badge, theme, API key…) keep today's routes; this map
// is what ties them back to their feature (title, history, sidebar).
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";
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

function owns(tab, name) {
  return tab.route === name || tab.covers?.includes(name);
}

export function featureTabUrl({ section, item, tab }) {
  return `/admin/features/${section.id}/${item.id}/${tab.id}`;
}

// The feature tab whose page (or one of its parents) is the given route.
export function featureTabForRoute(routeInfo, sections = adminIaSections()) {
  for (const route of routeInfos(routeInfo)) {
    const found = eachTab(
      sections,
      (section, item, tab) => owns(tab, route.name) && { section, item, tab }
    );
    if (found) {
      return found;
    }
  }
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
  return eachTab(
    sections,
    (section, item, tab) =>
      !item.shortcut &&
      adminIaForm(item, tab)?.embedsPage &&
      isTabPage(tab, routeInfo) &&
      featureTabUrl({ section, item, tab })
  );
}
