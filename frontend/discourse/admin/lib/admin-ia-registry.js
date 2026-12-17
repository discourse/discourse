// Spike: the admin IA registry, including features plugins added with
// `api.addAdminFeature`.
import { ADMIN_IA_SECTIONS } from "discourse/admin/lib/admin-ia";
import { adminIaForm } from "discourse/admin/lib/admin-ia-forms";
import { tabRouteLoaded } from "discourse/admin/lib/admin-ia-routes";
import { toggleSettingFor } from "discourse/admin/lib/admin-ia-toggles";
import {
  localizeAdminIaItem,
  localizeAdminIaSection,
} from "discourse/lib/admin-ia-i18n";
import {
  MODERATION_SECTION,
  moderatorShortcuts,
} from "discourse/lib/admin-ia-moderation";
import {
  placeAfter,
  pluginFeatures,
  pluginFeatureTabs,
  settingLevels,
} from "discourse/lib/admin-ia-plugin-features";
import PreloadStore from "discourse/lib/preload-store";
import { i18n } from "discourse-i18n";

// Tabs that left their feature: old URLs (History, Favorites) follow them.
const MOVED_TABS = {
  "tracking-and-seo/permalinks": {
    section: "organize-and-publish",
    item: "permalinks",
    tab: "permalinks",
  },
};

const SHOWN_LEVELS = ["common", "advanced", "form"];

const sectionName = (id) =>
  localizeAdminIaSection(ADMIN_IA_SECTIONS.find((s) => s.id === id)).name;

const destination = (tab) =>
  tab.href ?? (tab.route && [tab.route, ...(tab.routeModels ?? [])].join("/"));

// Tabs that open the same page are one tab: keep the first. A later one stays
// only for its settings, which need a section.
function withoutSamePageTabs(item) {
  const seen = new Set();
  const tabs = (item.tabs ?? []).filter((tab) => {
    const page = destination(tab);
    if (page && seen.has(page)) {
      return Boolean(tab.hasSettings);
    }
    seen.add(page);
    return true;
  });
  return tabs.length === (item.tabs ?? []).length ? item : { ...item, tabs };
}

function withPluginTabs(item) {
  const extra = pluginFeatureTabs(item.id);
  if (!extra.length) {
    return item;
  }

  const tabs = placeAfter(
    [...item.tabs],
    extra.map(({ after, tab }) => ({ after, entry: tab }))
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
    canonicalSectionName: section.name,
  }));

  return sections.map((section) =>
    section.id === MODERATION_SECTION
      ? { ...section, items: [...section.items, ...shortcuts] }
      : section
  );
}

function withoutUnloadedTabs(item) {
  return item.tabs ? { ...item, tabs: item.tabs.filter(tabRouteLoaded) } : item;
}

// Core items are listed in order; one with `after` is placed like a plugin's,
// so it can follow a plugin feature.
export function adminIaSections() {
  const sections = ADMIN_IA_SECTIONS.map((section) => {
    const items = placeAfter(
      section.items.filter((item) => !item.after).map(withPluginTabs),
      [
        ...section.items
          .filter((item) => item.after)
          .map((item) => ({ after: item.after, entry: withPluginTabs(item) })),
        ...pluginFeatures(section.id).map(({ after, item }) => ({
          after,
          entry: item,
        })),
      ]
    )
      .map((item) => withoutUnloadedTabs(withoutSamePageTabs(item)))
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

// What a tab holds. `settings` (a slice of settings, which can still link to
// today's page) and `editor` (one thing edited in place) become sections of
// the feature's page; `list` (records, embedded or still on today's page)
// stays a tab. A tab can say its `kind` when this guesses wrong.
export function tabKind(item, tab) {
  if (tab.kind) {
    return tab.kind;
  }
  const form = adminIaForm(item, tab);
  if (form?.ownsSettings) {
    return "editor";
  }
  if (form?.embedsPage) {
    return "list";
  }
  return !tab.hasSettings && (tab.route || tab.href) ? "list" : "settings";
}

// `simple`: one page of settings. `area`: settings in sections. `tool`: list
// tabs, then a Settings tab. `product`: has its own workspace.
export function featureShape(item) {
  if (item.workspace) {
    return "product";
  }
  const kinds = (item.tabs ?? []).map((tab) => tabKind(item, tab));
  if (kinds.includes("list")) {
    return "tool";
  }
  return kinds.length > 1 ? "area" : "simple";
}

const placedSettings = (item, tab) => {
  const levels = tabSettings(item, tab);
  return SHOWN_LEVELS.flatMap((level) => levels[level] ?? []);
};

// The settings a section lists as rows, common first. A form that owns its
// tab's settings shows them itself, and switches sit in headings.
export function sectionRows(item, tab) {
  if (adminIaForm(item, tab)?.ownsSettings) {
    return [];
  }
  const switches = [
    toggleSettingFor(item.id),
    toggleSettingFor(item.id, tab.id),
  ];
  return placedSettings(item, tab).filter((name) => !switches.includes(name));
}

// Every setting placed on a feature, its switch included, legacy left out.
export function featureSettingNames(item) {
  const names = (item.tabs ?? []).flatMap((tab) => [
    ...placedSettings(item, tab),
    toggleSettingFor(item.id, tab.id),
  ]);
  return [...new Set([...names, toggleSettingFor(item.id)])].filter(Boolean);
}

function pageSection(item, tab) {
  const isList = tabKind(item, tab) === "list";
  const form = adminIaForm(item, tab);
  const rows = sectionRows(item, tab);
  const toggleSetting = toggleSettingFor(item.id, tab.id);
  const page = !form?.embedsPage && Boolean(tab.route || tab.href);

  // A list keeps its page in its tab; only its settings need a section.
  const settings = rows.length || toggleSetting;
  if (isList ? !settings : !settings && !form && !page) {
    return;
  }
  return {
    id: tab.id,
    name: tab.name,
    description: tab.description,
    form: isList ? null : form?.component,
    page: !isList && page,
    rows,
    toggleSetting,
    count: placedSettings(item, tab).length,
    legacyCount: tabSettings(item, tab).legacy?.length ?? 0,
    tab,
  };
}

// What a feature's page is made of: its list tabs, in registry order, and its
// sections (former settings and editor tabs, and the settings of list tabs).
// A tool shows the sections in a Settings tab, after its lists.
export function featurePage(item) {
  const shape = featureShape(item);
  const tabs = item.tabs ?? [];
  const listTabs = tabs.filter((tab) => tabKind(item, tab) === "list");
  const sections = tabs.map((tab) => pageSection(item, tab)).filter(Boolean);
  const settingsTab =
    shape === "tool" && sections.length
      ? {
          id: listTabs.some((tab) => tab.id === "settings")
            ? "feature-settings"
            : "settings",
          name: i18n("admin.new_navigation.page.settings_tab"),
        }
      : null;

  return { shape, listTabs, sections, settingsTab };
}

// The tab a tool opens on: its first list that renders in the page, else its
// settings, else its first list (a link to today's page).
export function landingTab(item) {
  const { listTabs, settingsTab } = featurePage(item);
  return (
    listTabs.find((tab) => adminIaForm(item, tab)?.embedsPage) ??
    settingsTab ??
    listTabs[0]
  );
}

// Where a tab URL leads. A list tab and a tool's Settings tab are pages
// (`tab`). A tab that became a section sends you to it (`anchor`), on the
// feature's page or on its Settings tab (`tabId`). A tab that moved to
// another feature sends you there (`moved`).
export function resolveFeatureTab(item, tabId) {
  const { shape, listTabs, sections, settingsTab } = featurePage(item);
  if (settingsTab?.id === tabId) {
    return { tab: settingsTab, sections };
  }
  const tab = listTabs.find((t) => t.id === tabId);
  if (tab) {
    return { tab };
  }

  const moved = MOVED_TABS[`${item.id}/${tabId}`];
  if (moved) {
    return { moved };
  }

  if (sections.some((section) => section.id === tabId)) {
    return {
      anchor: sections.length > 1 ? tabId : null,
      tabId: shape === "tool" ? settingsTab.id : null,
    };
  }
  return {};
}
