// The admin navigation: its sections, the feature groups (pages of cards) the
// sidebar's headings link to, the features hidden from their section's page,
// and the features with their tabs, plugins' placed among core's. The server
// resolves it from the config/admin_features.yml files (`adminIa`, preloaded
// with an admin page or loaded by loadAdminFeatureData).
import { tracked } from "@glimmer/tracking";
import { getOwnerWithFallback } from "discourse/lib/get-owner";
import PreloadStore from "discourse/lib/preload-store";

// Bumped when the staff feature data arrives, so what reads it (the sidebar)
// recomputes.
class AdminIaData {
  @tracked version = 0;
}
export const adminIaData = new AdminIaData();

let core;

export function resetAdminIaCore() {
  core = undefined;
}

// A feature's routes, for the sidebar to highlight it on its pages.
export const tabRoutes = (tabs) =>
  [
    ...new Set(
      tabs.flatMap((tab) => [
        ...(tab.route ? [tab.route] : []),
        ...(tab.covers ?? []),
        ...(tab.details ?? []),
      ])
    ),
  ].sort();

// A tab that exists only while a setting is on (`requires_setting`), e.g.
// Manage account's placeholder pages on a sandbox acting as hosted.
export function settingAllows(tab) {
  return (
    !tab.requiresSetting ||
    Boolean(
      getOwnerWithFallback().lookup("service:site-settings")?.[
        tab.requiresSetting
      ]
    )
  );
}

// The tab a link to a feature opens, of those the site has.
export function openingTabId(item) {
  const tabs = (item.tabs ?? []).filter(settingAllows);
  return (
    tabs.find((tab) => tab.overview) ??
    tabs.find((tab) => !tab.advanced) ??
    tabs[0]
  )?.id;
}

// What the sidebar needs of a feature: core's are highlighted on the routes
// of their own tabs, plugins' features keep their tabs and plugin.
function navItem(item) {
  if (item.plugin) {
    return item;
  }
  const own = item.tabs.filter((tab) => !tab.plugin);
  const nav = {
    id: item.id,
    icon: item.icon,
    openingTab: openingTabId(item),
  };
  if (!item.tabs.some(settingAllows)) {
    nav.empty = true;
  }
  const routes = tabRoutes(own);
  if (routes.length) {
    nav.routes = routes;
  }
  if (item.moderator) {
    nav.moderator = true;
  }
  // Tabs plugins add that open one of their pages for given models (Search ›
  // AI search): that page belongs to this feature.
  const targets = item.tabs.filter(
    (tab) => tab.plugin && tab.route && tab.routeModels
  );
  if (targets.length) {
    nav.routeTargets = targets;
  }
  return nav;
}

// A section in the sidebar: highlighted on its features' routes (plugin tabs
// by their route only), on a plugin tab's route for its models only, and on
// the other pages of the plugins it places.
function navSection(section, plugins) {
  const pluginTabs = section.items.flatMap((item) =>
    item.tabs.filter((tab) => item.plugin || tab.plugin)
  );
  return {
    id: section.id,
    icon: section.icon,
    routes: [
      ...tabRoutes(
        section.items
          .filter((item) => !item.plugin)
          .flatMap((item) => item.tabs.filter((tab) => !tab.plugin))
      ),
      ...pluginTabs.map((tab) => tab.route).filter(Boolean),
    ],
    plugins: [
      ...plugins,
      ...section.items.map((item) => item.plugin).filter(Boolean),
      // Tabs plugins add to a feature that isn't theirs.
      ...section.items
        .flatMap((item) => item.tabs.map((tab) => [item, tab.plugin]))
        .filter(([item, plugin]) => plugin && plugin !== item.plugin)
        .map(([, plugin]) => plugin),
    ],
    items: section.items.map(navItem),
    ...(pluginTabs.some((tab) => tab.route && tab.routeModels)
      ? {
          routeTargets: pluginTabs.filter(
            (tab) => tab.route && tab.routeModels
          ),
        }
      : {}),
    ...(section.items.some((item) => item.moderator)
      ? { moderator: true }
      : {}),
  };
}

function build(data) {
  const features = data.features ?? [];
  const sections = (data.sections ?? []).map(({ id, icon, plugin }) => ({
    id,
    icon,
    ...(plugin ? { plugin } : {}),
    items: features
      .filter((feature) => feature.section === id)
      .map(({ item, tabs }) => ({ ...item, tabs: tabs ?? [] })),
  }));
  return {
    sections,
    navSections: sections.map((section) =>
      navSection(
        section,
        data.sections.find((s) => s.id === section.id).plugins ?? []
      )
    ),
    groups: data.groups ?? [],
    sidebar: data.sidebar ?? [],
    hidden: data.hidden ?? [],
    cardToggles: data.cardToggles ?? [],
  };
}

function coreMap() {
  // Read so callers recompute once the staff feature data arrives.
  // eslint-disable-next-line no-unused-expressions
  adminIaData.version;
  core ??= build(PreloadStore.get("adminIa") ?? {});
  return core;
}

/**
 * The feature with this id and the section it's in, among `sections` (any of
 * the section lists: all, visible to a user, the sidebar's). Shortcuts are
 * cards standing for a feature elsewhere, not the feature.
 *
 * @param {Array<Object>} sections
 * @param {string} itemId
 * @returns {{section: Object, item: Object}|undefined}
 */
export function findFeatureIn(sections, itemId) {
  for (const section of sections) {
    const item = section.items.find((i) => i.id === itemId && !i.shortcut);
    if (item) {
      return { section, item };
    }
  }
}

// The sections, each with its features (core's and plugins') and their tabs.
export function adminIaCoreSections() {
  return coreMap().sections;
}

// What the sidebar needs of core's sections: ids, icons, the routes and
// plugins that highlight them, and their features.
export function adminIaNavCoreSections() {
  return coreMap().navSections;
}

// The groups (pages of cards) the sidebar's headings link to. A group's id is
// its own section's: its page shows that section's features, minus the hidden
// ones.
export function adminIaNavGroups() {
  return coreMap().groups;
}

// The admin sidebar's headings below Favorites, each with links to groups'
// pages of cards (`group`) or straight to features (`item`).
export function adminIaNavSidebar() {
  return coreMap().sidebar;
}

// Features that aren't on their section's page (Home covers Updates,
// Manage account and Support).
export function adminIaHiddenItems() {
  return coreMap().hidden;
}

// Settings that switch one card's tool on a tab, in the card's header.
export function adminIaCardToggles() {
  return coreMap().cardToggles;
}

const allItems = () =>
  adminIaCoreSections().flatMap((section) => section.items);

/**
 * The site setting that switches a feature (or one of its tabs) on and off:
 * `toggle_setting` in config/admin_features.yml, core's or a plugin's.
 * Settings a site doesn't have (plugin not installed) are skipped at
 * runtime, so a feature only gets a toggle where it can be switched.
 *
 * @param {string} itemId
 * @param {string} [tabId]
 * @returns {string|undefined}
 */
export function toggleSettingFor(itemId, tabId) {
  const items = allItems().filter((item) => item.id === itemId);
  if (!tabId) {
    return items.find((item) => item.toggleSetting)?.toggleSetting;
  }
  return items
    .flatMap((item) => item.tabs)
    .find((tab) => tab.id === tabId && tab.toggleSetting)?.toggleSetting;
}

// Every setting that switches a feature, a tab or a card (`card_toggles`) on
// and off.
export function allToggleSettings() {
  return [
    ...new Set(
      allItems()
        .flatMap((item) => [item, ...item.tabs])
        .map((entry) => entry.toggleSetting)
        .concat(adminIaCardToggles())
        .filter(Boolean)
    ),
  ];
}
