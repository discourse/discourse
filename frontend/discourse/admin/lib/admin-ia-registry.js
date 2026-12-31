// Spike: the admin IA registry: the features and tabs the server resolves
// from the config/admin_features.yml files (core's and plugins'), as this
// user can open them, named in their locale.
import {
  adminIaGroupCards,
  adminIaGroupParts,
  adminIaGroups,
} from "discourse/lib/admin-ia-groups";
import {
  localizeAdminIaItem,
  localizeAdminIaSection,
} from "discourse/lib/admin-ia-i18n";
import {
  MODERATION_SECTION,
  moderatorShortcuts,
} from "discourse/lib/admin-ia-moderation";
import {
  moderatorOverview,
  settingLevels,
} from "discourse/lib/admin-ia-plugin-features";
import { tabRouteLoaded } from "discourse/lib/admin-ia-routes";
import {
  adminIaCoreSections,
  adminIaHiddenItems,
  findFeatureIn,
  needsSetupFirst,
  tabAvailable,
} from "discourse/lib/admin-ia-sections";
import PreloadStore from "discourse/lib/preload-store";
import { i18n } from "discourse-i18n";

const sectionName = (id) =>
  localizeAdminIaSection(adminIaCoreSections().find((s) => s.id === id)).name;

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
    moderatorShortcut: true,
    canonicalItem: item.id,
    canonicalSection: section.id,
    // Hidden features (Updates, Support) aren't on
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

// A plugin that is off has no pages, so a shortcut to one of its features or
// tabs has nothing to open.
function withoutDeadShortcuts(sections) {
  const features = new Map(
    sections
      .flatMap((section) => section.items)
      .filter((item) => !item.shortcut)
      .map((item) => [item.id, item])
  );
  const opens = ({ canonicalItem, canonicalTab }) => {
    const feature = features.get(canonicalItem);
    return canonicalTab
      ? feature?.tabs.some((tab) => tab.id === canonicalTab)
      : Boolean(feature);
  };
  return sections.map((section) => ({
    ...section,
    items: section.items.filter((item) => !item.shortcut || opens(item)),
  }));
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
          (tab) => tabRouteLoaded(tab) && tabAvailable(tab)
        ),
      }
    : item;
}

// Whether saving these settings turned on a plugin whose pages aren't here, or
// turned off one whose pages are: its code comes and goes with a page load.
export function changesPluginPages(saved) {
  return (PreloadStore.get("adminIa")?.features ?? []).some(({ tabs = [] }) =>
    tabs.some(
      (tab) =>
        (pluginTurned(true, tab, saved) && !tabRouteLoaded(tab)) ||
        (pluginTurned(false, tab, saved) && tab.route && tabRouteLoaded(tab))
    )
  );
}

export function pluginTurned(on, tab, saved) {
  const value =
    saved[PreloadStore.get("adminFeatures")?.pluginSwitches?.[tab.plugin]];
  return value !== undefined && (String(value) === "true") === on;
}

// The Advanced list comes last, wherever a plugin places it (post 104).
function inTabOrder(item) {
  if (!item.tabs) {
    return item;
  }
  const rank = (tab) => (tab.advanced ? 1 : 0);
  return { ...item, tabs: item.tabs.toSorted((a, b) => rank(a) - rank(b)) };
}

// Every feature whose tabs leave settings out gets an Advanced tab, last,
// listing them as a dense list (About your site's is in the registry).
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
    nameKey: null,
    advanced: true,
    hasSettings: true,
  };
  return { ...item, tabs: [...tabs, advanced] };
}

// A feature that needs setup before its switch can be turned on has a Set up
// card leading its first tab. A tab with nothing else is named after it.
function withSetupTab(item) {
  const [first, ...rest] = item.tabs ?? [];
  if (!first || !needsSetupFirst(item) || first.route) {
    return item;
  }
  const own = [item.toggleSetting, ...(item.setupSettings ?? [])];
  const { common = [], form = [], advanced = [] } = tabSettings(item, first);
  const setupOnly = [...common, ...form, ...advanced].every((name) =>
    own.includes(name)
  );
  const name = setupOnly
    ? i18n("admin.new_navigation.tab.setup_name")
    : first.name;
  return {
    ...item,
    tabs: [{ ...first, name, setup: true, setupOnly }, ...rest],
  };
}

// `everyTab` keeps the tabs left out while a plugin or setting is off.
export function adminIaSections({ everyTab = false } = {}) {
  const sections = adminIaCoreSections().map((section) => {
    const items = section.items
      .map((item) => (item.plugin ? item : withoutSamePageTabs(item)))
      .map(withOverviewAccess)
      .map((item) => (everyTab ? item : withoutUnloadedTabs(item)))
      .filter((item) => item.shortcut || item.tabs.length)
      .map(inTabOrder)
      .map(withAdvancedTab);

    return {
      ...localizeAdminIaSection(section),
      items: items
        .map((item) => localizeAdminIaItem(item, sectionName))
        .map(withSetupTab),
    };
  });
  return withModeratorShortcuts(withoutDeadShortcuts(sections));
}

// What a staff member can use: admins see everything; moderators see only the
// tabs marked `moderator`, and the items and sections that have some.
export function visibleAdminIaSections(user) {
  const sections = adminIaSections();
  if (user?.admin) {
    // Admins reach Users, Groups, Reports… from their own pages, so
    // Moderation lists only its own features (PM 420271 post 236).
    return sections.map((section) =>
      section.id === MODERATION_SECTION
        ? {
            ...section,
            items: section.items.filter((item) => !item.moderatorShortcut),
          }
        : section
    );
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

// The sections All features lists: moderators reach their features through
// Moderation only, so admins can point at one place. A shortcut within its own
// section (What's new) is left out, as the feature it opens is listed too.
export function listedAdminIaSections(user) {
  const sections = visibleAdminIaSections(user)
    .map((section) => ({
      ...section,
      items: section.items.filter(
        (item) => !item.shortcut || item.canonicalSection
      ),
    }))
    .filter((section) => section.items.length);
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
      adminIaCoreSections().find((s) => s.id === id)
    );
    const parts = adminIaGroupParts(group, sections);
    const headed =
      group.entries.length > 1 || items.some((item) => item.heading);
    return { ...own, items, parts: headed ? parts : [] };
  }
  // A group without cards (no plugin adds any) is its section's empty page.
  return sections.find((section) => section.id === id);
}

/**
 * A feature's tabs for its page of cards, under the headings of its `tiles`
 * in admin_features.yml. Tabs no heading names come first, without one.
 *
 * @param {Object} item
 * @returns {Array<{id: string, title: string|undefined, tabs: Array<Object>}>}
 */
export function featureTabParts(item) {
  const tiles = item.tiles ?? [];
  const named = new Set(tiles.flatMap((part) => part.tabs));
  return [
    { id: item.id, tabs: item.tabs.filter((tab) => !named.has(tab.id)) },
    ...tiles.map(({ heading, tabs }) => ({
      id: heading,
      title: i18n(`admin.new_navigation.registry.headings.${heading}`),
      tabs: tabs
        .map((id) => item.tabs.find((tab) => tab.id === id))
        .filter(Boolean),
    })),
  ].filter((part) => part.tabs.length);
}

// A feature by its id (ids are unique), with the section it sits in.
export function findAdminIaFeature(itemId, user = { admin: true }) {
  return findFeatureIn(visibleAdminIaSections(user), itemId);
}

// A card standing in another section for a feature (or one of its tabs).
export function findAdminIaShortcut(itemId, user = { admin: true }) {
  for (const section of visibleAdminIaSections(user)) {
    const item = section.items.find((i) => i.id === itemId && i.shortcut);
    if (item) {
      return item;
    }
  }
}

// Where a shortcut goes: the tab it names, or its feature's first.
export function shortcutPath(item, user = { admin: true }) {
  const tab =
    item.canonicalTab ??
    findAdminIaFeature(item.canonicalItem, user)?.item.tabs[0].id;
  return ["/admin/features", item.canonicalItem, tab].filter(Boolean).join("/");
}

// A feature by the page it is on (Site › Search). One that is its own place in
// the sidebar (Workflows) goes by its name alone.
export function featurePath(pageName, item) {
  return pageName === item.name ? item.name : `${pageName} › ${item.name}`;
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
// form settings, the Advanced tab gets their advanced ones (and any placed on
// it), and the feature's legacy settings are listed as the Advanced tab's
// legacy, shown only in All settings.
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
