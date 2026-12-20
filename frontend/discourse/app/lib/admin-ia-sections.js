// Core's admin navigation: its sections, the feature groups the sidebar's
// Features section links to, the features hidden from their section's page,
// and core's features with their tabs. The server sends it from
// config/admin_features.yml (`adminIa`, preloaded with an admin page or
// loaded by loadAdminFeatureData); admin-ia-plugin-features.js adds what
// plugins declare.
import { tracked } from "@glimmer/tracking";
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

// What the sidebar needs of a feature.
function navItem(item) {
  const nav = { id: item.id, icon: item.icon };
  if (!item.tabs?.length) {
    nav.empty = true;
  }
  const routes = tabRoutes(item.tabs ?? []);
  if (routes.length) {
    nav.routes = routes;
  }
  if (item.moderator) {
    nav.moderator = true;
  }
  return nav;
}

function build(data) {
  const features = data.features ?? [];
  const sections = (data.sections ?? []).map(({ id, icon }) => ({
    id,
    icon,
    items: features
      .filter((feature) => feature.section === id)
      .map(({ item, tabs }) => ({ ...item, tabs: tabs ?? [] })),
  }));
  const navSections = sections.map((section) => ({
    id: section.id,
    icon: section.icon,
    routes: tabRoutes(section.items.flatMap((item) => item.tabs)),
    plugins: data.sections.find((s) => s.id === section.id).plugins ?? [],
    items: section.items.map(navItem),
    ...(section.items.some((item) => item.moderator)
      ? { moderator: true }
      : {}),
  }));
  return {
    sections,
    navSections,
    groups: data.groups ?? [],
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

// Core's sections, each with its features and their tabs.
export function adminIaCoreSections() {
  return coreMap().sections;
}

// What the sidebar needs of core's sections: ids, icons, the routes and
// plugins that highlight them, and their features.
export function adminIaNavCoreSections() {
  return coreMap().navSections;
}

// The groups the sidebar's Features section links to. A group's id is
// its own section's; its page of cards shows that section's features and each
// `card` section as one card (`after` a feature), minus the hidden features.
export function adminIaNavGroups() {
  return coreMap().groups;
}

// Features that aren't on their section's page (Dashboard is pinned, Home
// covers Updates).
export function adminIaHiddenItems() {
  return coreMap().hidden;
}

// Settings that switch one card's tool on a tab, in the card's header.
export function adminIaCardToggles() {
  return coreMap().cardToggles;
}
