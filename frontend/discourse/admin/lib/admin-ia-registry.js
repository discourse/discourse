// The admin IA registry: the map the server sends (adminIaMapSections),
// with plugins' features and tabs placed in it.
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
  settingLevels,
} from "discourse/admin/lib/admin-ia-plugin-features";
import { tabRouteLoaded } from "discourse/admin/lib/admin-ia-routes";
import {
  adminIaData,
  adminIaHiddenItems,
  adminIaMapSections,
} from "discourse/admin/lib/admin-ia-sections";
import { getOwnerWithFallback } from "discourse/lib/get-owner";
import PreloadStore from "discourse/lib/preload-store";
import { i18n } from "discourse-i18n";

const sectionName = (id) =>
  localizeAdminIaSection(adminIaData().sections.find((s) => s.id === id)).name;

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
    canonicalSectionName: adminIaHiddenItems().includes(item.id)
      ? undefined
      : section.name,
  }));

  return sections.map((section) =>
    section.id === MODERATION_SECTION
      ? { ...section, items: [...section.items, ...shortcuts] }
      : section
  );
}

// Tabs that exist only while a setting is on (`requiresSetting`), like
// today's sidebar links, or for what the current user is offered
// (`requiresUser`), like today's buttons.
export function tabEnabled(tab) {
  const owner = getOwnerWithFallback();
  return (
    (!tab.requiresSetting ||
      Boolean(owner.lookup("service:site-settings")[tab.requiresSetting])) &&
    (!tab.requiresUser ||
      Boolean(owner.lookup("service:current-user")?.[tab.requiresUser]))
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
        tabs: item.tabs.filter((tab) => tabRouteLoaded(tab) && tabEnabled(tab)),
      }
    : item;
}

// An Overview comes first and the Advanced list last, wherever a plugin
// places them.
function inTabOrder(item) {
  if (!item.tabs) {
    return item;
  }
  const rank = (tab) => (tab.overview ? 0 : tab.advanced ? 2 : 1);
  return { ...item, tabs: item.tabs.toSorted((a, b) => rank(a) - rank(b)) };
}

// Every feature whose tabs leave settings out (advanced level) gets an
// Advanced tab, last and for admins only, listing them as a dense list
// (About your site declares its own in config/admin_features.yml).
function withAdvancedTab(item) {
  const tabs = item.tabs ?? [];
  if (
    item.shortcut ||
    tabs.some((tab) => tab.advanced) ||
    !tabs.some((tab) => ownTabSettings(item, tab).advanced?.length)
  ) {
    return item;
  }
  const advanced = {
    id: "advanced",
    name: i18n("admin.new_navigation.tab.advanced_name"),
    advanced: true,
    hasSettings: true,
  };
  return { ...item, tabs: [...tabs, advanced] };
}

// `everyTab` keeps the tabs left out while a plugin or setting is off.
export function adminIaSections({ everyTab = false } = {}) {
  const sections = adminIaMapSections().map((section) => {
    const items = section.items
      .map((item) => (item.plugin ? item : withoutSamePageTabs(item)))
      .map(withOverviewAccess)
      .map((item) => (everyTab ? item : withoutUnloadedTabs(item)))
      .filter((item) => item.shortcut || item.tabs.length)
      .map(inTabOrder)
      .map(withAdvancedTab);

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
      adminIaData().sections.find((s) => s.id === id)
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
function ownTabSettings(item, tab) {
  if (tab.settings) {
    return settingLevels(tab.settings);
  }
  return PreloadStore.get("adminTabSettings")?.[`${item.id}/${tab.id}`] ?? {};
}

// In a feature with an Advanced tab, the other tabs keep their common and
// form settings, the Advanced tab lists their advanced ones (and any placed
// on it), and the feature's legacy settings are the Advanced tab's legacy,
// shown only in All settings.
export function tabSettings(item, tab) {
  if (!item.tabs?.some((t) => t.advanced)) {
    return ownTabSettings(item, tab);
  }
  if (!tab.advanced) {
    const { common, form } = ownTabSettings(item, tab);
    return nonEmptyLevels({ common, form });
  }
  const common = [];
  const legacy = [];
  for (const other of item.tabs) {
    const levels = ownTabSettings(item, other);
    if (other.id === tab.id) {
      common.push(...(levels.common ?? []), ...(levels.form ?? []));
    }
    common.push(...(levels.advanced ?? []));
    legacy.push(...(levels.legacy ?? []));
  }
  return nonEmptyLevels({ common, legacy });
}

const nonEmptyLevels = (levels) =>
  Object.fromEntries(
    Object.entries(levels).filter(([, names]) => names?.length)
  );
