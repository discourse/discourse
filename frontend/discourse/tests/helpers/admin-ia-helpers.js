import { tracked } from "@glimmer/tracking";
import {
  placeAfter,
  resetAdminFeatures,
  settingLevels,
} from "discourse/lib/admin-ia-plugin-features";
import PreloadStore from "discourse/lib/preload-store";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

// Places what a plugin's config/admin_features.yml declares in the admin
// navigation the server sends (`adminIa`), as AdminFeatureData does: a
// feature (`{ section, after, before, item, tabs }`)…
export function addAdminFeature({ section, after, before, item, tabs = [] }) {
  const data = PreloadStore.get("adminIa");
  const placedTabs = tabs.map((tab) => pluginTab(item.id, tab));
  const feature = {
    section,
    item: {
      plugin: "test-plugin",
      ...item,
      ...(item.moderator || placedTabs.some((tab) => tab.moderator)
        ? { moderator: true }
        : {}),
    },
    tabs: placedTabs,
  };
  const own = data.features
    .filter((f) => f.section === section)
    .map((f) => ({ id: f.item.id, feature: f }));
  const placed = placeAfter(own, [
    { after, before, entry: { id: item.id, feature } },
  ]).map((entry) => entry.feature);
  store({
    ...data,
    features: [
      ...data.features.filter((f) => f.section !== section),
      ...placed,
    ],
  });
}

// …or a tab on an existing feature (`{ section, item, after, before, tab }`).
export function addAdminFeatureTab({ item: itemId, after, before, tab }) {
  const data = PreloadStore.get("adminIa");
  const placedTab = pluginTab(itemId, { plugin: "test-plugin", ...tab });
  store({
    ...data,
    features: data.features.map((feature) =>
      feature.item.id === itemId
        ? {
            ...feature,
            item: placedTab.moderator
              ? { ...feature.item, moderator: true }
              : feature.item,
            tabs: placeAfter(
              [...(feature.tabs ?? [])],
              [{ after, before, entry: placedTab }]
            ),
          }
        : feature
    ),
  });
}

// A plugin tab shows settings when its plugin places some on it or it lists
// them.
function pluginTab(itemId, tab) {
  const levels = settingLevels(
    tab.settings ??
      PreloadStore.get("adminTabSettings")?.[`${itemId}/${tab.id}`]
  );
  return {
    ...tab,
    hasSettings: Object.values(levels).some((names) => names.length),
  };
}

function store(data) {
  PreloadStore.store("adminIa", data);
  resetAdminFeatures();
}

// Features like the ones bundled plugins declare in config/admin_features.yml
// (preloaded as `adminFeatures`), for tests that need a plugin's feature.
export const chatFeature = () => ({
  section: "spaces",
  after: "discussion",
  item: {
    id: "chat",
    name: "Chat",
    icon: "comment",
    plugin: "chat",
    toggleSetting: "chat_enabled",
    isNew: true,
  },
  tabs: [{ id: "settings", name: "Settings", settings: ["chat_enabled"] }],
});

export const translationShortcut = () => ({
  section: "ai",
  item: {
    id: "translation",
    name: "Translation",
    icon: "language",
    shortcut: true,
    canonicalItem: "localization",
    canonicalSection: "site",
    canonicalTab: "ai-translation",
  },
  tabs: [],
});

// A few core tabs' settings as site_settings.yml places them (preloaded as
// `adminTabSettings`).
export const tabSettings = () => ({
  "branding/logo": {
    common: ["logo_small", "logo"],
    advanced: ["digest_logo"],
  },
  "discussion/posting": { legacy: ["title_prettify", "allow_uppercase_posts"] },
});

export function setupTabSettings(hooks) {
  hooks.beforeEach(() => PreloadStore.store("adminTabSettings", tabSettings()));
}

export function setupPluginFeatures(hooks) {
  hooks.beforeEach(() => {
    addAdminFeature(chatFeature());
    addAdminFeature(translationShortcut());
  });
  hooks.afterEach(() => resetAdminFeatures());
}

// Stands in for a feature tab's query params in component tests: pass
// `values` as @queryParams and `change` as @onChangeQueryParams.
export class TabQueryParams {
  @tracked values;

  change = (changes) => (this.values = { ...this.values, ...changes });

  constructor(values = {}) {
    this.values = values;
  }
}

// Answers the admin's site settings requests with `settings` (each with the
// fields the server sends; `setting` is its name).
export function stubSiteSettings(settings) {
  pretender.get("/admin/config/site_settings.json", () =>
    response({ site_settings: settings })
  );
}
