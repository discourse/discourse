// The admin IA registry, including features plugins added with
// `api.addAdminFeature`.
import { ADMIN_IA_SECTIONS } from "discourse/admin/lib/admin-ia";
import { featurePath } from "discourse/admin/lib/admin-ia-feature-route";
import {
  adminIaGroupCards,
  adminIaGroups,
} from "discourse/admin/lib/admin-ia-groups";
import {
  localizeAdminIaItem,
  localizeAdminIaSection,
} from "discourse/admin/lib/admin-ia-i18n";
import {
  MODERATION_SECTION,
  moderatorShortcuts,
} from "discourse/admin/lib/admin-ia-moderation";
import {
  moderatorOverview,
  placeAfter,
  pluginFeatures,
  pluginFeatureTabs,
  settingLevels,
} from "discourse/admin/lib/admin-ia-plugin-features";
import { tabRouteLoaded } from "discourse/admin/lib/admin-ia-routes";
import { ADMIN_IA_HIDDEN_ITEMS } from "discourse/admin/lib/admin-ia-sections";
import { getOwnerWithFallback } from "discourse/lib/get-owner";
import PreloadStore from "discourse/lib/preload-store";

const sectionName = (id) =>
  localizeAdminIaSection(ADMIN_IA_SECTIONS.find((s) => s.id === id)).name;

const destination = (tab) =>
  !tab.hasSettings &&
  (tab.href ?? [tab.route, ...(tab.routeModels ?? [])].join("/"));

// Tabs that all open the same page are one page: keep the first, so the
// feature has no tabs to pick from (e.g. Dashboard).
function withoutSamePageTabs(item) {
  const [first, ...rest] = item.tabs ?? [];
  const page = first && destination(first);
  return page && rest.length && rest.every((tab) => destination(tab) === page)
    ? { ...item, tabs: [first] }
    : item;
}

function withPluginTabs(item) {
  const extra = pluginFeatureTabs(item.id);
  if (!extra.length) {
    return item;
  }

  const tabs = placeAfter(
    [...item.tabs],
    extra.map(({ after, before, tab }) => ({ after, before, entry: tab }))
  );
  return {
    ...item,
    tabs,
    moderator: item.moderator || extra.some(({ tab }) => tab.moderator),
  };
}

function withModeratorShortcuts(sections) {
  const shortcuts = moderatorShortcuts(sections).map(({ section, item }) => ({
    id: item.id,
    icon: item.icon,
    name: item.name,
    description: item.description,
    moderator: true,
    shortcut: true,
    canonicalItem: item.id,
    canonicalSection: section.id,
    // Hidden features (Dashboard is pinned, Home covers Updates) aren't on
    // their section's page, so the card doesn't send you looking there.
    canonicalSectionName: ADMIN_IA_HIDDEN_ITEMS.includes(item.id)
      ? undefined
      : section.name,
  }));

  return sections.map((section) =>
    section.id === MODERATION_SECTION
      ? { ...section, items: [...section.items, ...shortcuts] }
      : section
  );
}

// Tabs that exist only while a setting is on, like today's sidebar links.
const TAB_SETTINGS = {
  "composer/form-templates": "enable_form_templates",
};

function tabEnabled(item, tab) {
  const setting = TAB_SETTINGS[`${item.id}/${tab.id}`];
  return (
    !setting ||
    Boolean(getOwnerWithFallback().lookup("service:site-settings")[setting])
  );
}

function withOverviewAccess(item) {
  return item.tabs?.some((tab) => tab.overview)
    ? {
        ...item,
        tabs: item.tabs.map((tab) =>
          tab.overview ? { ...tab, moderator: moderatorOverview(item.id) } : tab
        ),
      }
    : item;
}

function withoutUnloadedTabs(item) {
  return item.tabs
    ? {
        ...item,
        tabs: item.tabs.filter(
          (tab) => tabRouteLoaded(tab) && tabEnabled(item, tab)
        ),
      }
    : item;
}

export function adminIaSections() {
  const sections = ADMIN_IA_SECTIONS.map((section) => {
    const items = placeAfter(
      section.items.map((item) => withoutSamePageTabs(withPluginTabs(item))),
      pluginFeatures(section.id).map(({ after, before, item }) => ({
        after,
        before,
        entry: item,
      }))
    )
      .map(withOverviewAccess)
      .map(withoutUnloadedTabs)
      .filter((item) => item.shortcut || item.tabs.length);

    return {
      ...localizeAdminIaSection(section),
      items: items.map((item) => localizeAdminIaItem(item, sectionName)),
    };
  });
  return withModeratorShortcuts(sections);
}

// What a staff member can use: admins see everything; moderators see only the
// tabs marked `moderator`, and the items and sections that have some.
export function visibleAdminIaSections(user) {
  const sections = adminIaSections();
  if (user?.admin) {
    return sections;
  }

  return sections
    .map((section) => ({
      ...section,
      items: section.items
        .filter((item) => item.moderator)
        .map((item) =>
          item.shortcut
            ? item
            : { ...item, tabs: item.tabs.filter((tab) => tab.moderator) }
        )
        .filter((item) => item.shortcut || item.tabs.length),
    }))
    .filter((section) => section.items.length);
}

// The page of a feature (not a shortcut to it) the user can see, or null.
export function adminIaFeaturePath(itemId, user) {
  const section = visibleAdminIaSections(user).find((s) =>
    s.items.some((item) => item.id === itemId && !item.shortcut)
  );
  return section ? featurePath(itemId) : null;
}

// The sections All features lists: moderators reach their features through
// Moderation only, so admins can point at one place.
export function listedAdminIaSections(user) {
  const sections = visibleAdminIaSections(user).filter(
    (section) => section.items.length
  );
  return user?.admin
    ? sections
    : sections.filter((section) => section.id === MODERATION_SECTION);
}

export function findAdminIaSection(id, user = { admin: true }) {
  return visibleAdminIaSections(user).find((section) => section.id === id);
}

// A section's page: a group's page shows its cards, any other section
// its features.
export function findAdminIaPage(id, user = { admin: true }) {
  const sections = visibleAdminIaSections(user);
  const group = adminIaGroups().find((g) => g.id === id);
  if (!group) {
    return sections.find((section) => section.id === id);
  }
  const items = adminIaGroupCards(group, sections);
  if (items.length) {
    const own = localizeAdminIaSection(
      ADMIN_IA_SECTIONS.find((s) => s.id === id)
    );
    return { ...own, items };
  }
}

// A feature the user can see, found by its id alone (feature ids are
// unique).
export function findAdminIaFeature(itemId, user = { admin: true }) {
  return visibleAdminIaSections(user)
    .flatMap((section) => section.items)
    .find((item) => item.id === itemId && !item.shortcut);
}

export function findAdminIaItem(sectionId, itemId, user = { admin: true }) {
  return findAdminIaSection(sectionId, user)?.items.find(
    (item) => item.id === itemId && !item.shortcut
  );
}

// Site settings for a tab, by level: a plugin tab lists its own; core tabs
// come from each setting's `admin_tab` and `admin_level` in site_settings.yml
// (preloaded as `adminTabSettings`).
export function tabSettings(item, tab) {
  if (tab.settings) {
    return settingLevels(tab.settings);
  }
  return PreloadStore.get("adminTabSettings")?.[`${item.id}/${tab.id}`] ?? {};
}
