// The admin navigation's map as the server resolves it for the current user
// (`adminIa` from GET /admin/features/registry.json, see AdminFeatureData):
// its sections, the groups the sidebar's Features section links to, the
// features hidden from their section's page, and the features with their
// tabs, plugins' placed among core's.
import { tracked } from "@glimmer/tracking";
import PreloadStore from "discourse/lib/preload-store";

const EMPTY = { sections: [], groups: [], hidden: [], features: [] };

// Bumped when the map arrives, so what reads it recomputes.
class AdminIaState {
  @tracked version = 0;
}
const state = new AdminIaState();

let cached;

export function adminIaChanged() {
  cached = undefined;
  state.version++;
}

export function adminIaData() {
  // Read so callers recompute once the map arrives.
  // eslint-disable-next-line no-unused-expressions
  state.version;
  return PreloadStore.get("adminIa") ?? EMPTY;
}

const toItem = ({ item, tabs }) => ({ ...item, tabs: tabs ?? [] });

// Recomputed only when the map changes (a test stores a new one).
function derived() {
  const data = adminIaData();
  if (cached?.data !== data) {
    const sectionIds = new Set(data.sections.map((s) => s.id));
    cached = {
      data,
      sections: data.sections.map((section) => ({
        id: section.id,
        icon: section.icon,
        items: data.features
          .filter((f) => f.section === section.id)
          .map(toItem),
      })),
      unplaced: data.features.filter((f) => !sectionIds.has(f.section)),
      navSections: data.sections.map((section) =>
        navSection(
          section,
          data.features.filter((f) => f.section === section.id)
        )
      ),
    };
  }
  return cached;
}

// Routes a core feature's own tabs open, cover or show details of, for
// highlighting.
const coreRoutes = (tabs) =>
  [
    ...new Set(
      tabs
        .filter((tab) => !tab.plugin)
        .flatMap((tab) => [
          tab.route,
          ...(tab.covers ?? []),
          ...(tab.details ?? []),
        ])
        .filter(Boolean)
    ),
  ].sort();

// A sidebar section: core's features by the routes their tabs cover,
// plugins' features as they are.
function navSection(section, features) {
  const items = features.map(({ item, tabs = [] }) => {
    if (item.plugin) {
      return toItem({ item, tabs });
    }
    const routes = coreRoutes(tabs);
    return {
      id: item.id,
      icon: item.icon,
      ...(routes.length && { routes }),
      ...(item.moderator && { moderator: true }),
      ...(!tabs.length && { empty: true }),
    };
  });
  const coreFeatures = features.filter(({ item }) => !item.plugin);
  return {
    id: section.id,
    icon: section.icon,
    routes: [
      ...new Set(coreFeatures.flatMap(({ tabs = [] }) => coreRoutes(tabs))),
    ].sort(),
    plugins: section.plugins ?? [],
    items,
    ...(coreFeatures.some(({ item }) => item.moderator) && { moderator: true }),
  };
}

/**
 * The sections with their features (`items`) and tabs.
 *
 * @returns {Array<object>}
 */
export function adminIaMapSections() {
  return derived().sections;
}

/**
 * Plugins' features whose section doesn't exist.
 *
 * @returns {Array<object>} `{ section, item, tabs }`s
 */
export function adminIaUnplacedFeatures() {
  return derived().unplaced;
}

/**
 * The sidebar's sections: each feature's routes, and the plugins whose
 * settings sit in the section.
 *
 * @returns {Array<object>}
 */
export function adminIaBaseNavSections() {
  return derived().navSections;
}

export function adminIaNavGroups() {
  return adminIaData().groups;
}

export function adminIaHiddenItems() {
  return adminIaData().hidden;
}
