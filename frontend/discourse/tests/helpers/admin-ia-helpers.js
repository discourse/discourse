import { tracked } from "@glimmer/tracking";
import { resetAdminFeatures } from "discourse/lib/admin-ia-plugin-features";
import PreloadStore from "discourse/lib/preload-store";

// Adds what a plugin's config/admin_features.yml declares to the preloaded
// staff feature data: a feature (`{ section, after, before, item, tabs }`)…
export function addAdminFeature(feature) {
  preloadAdminFeatures({ features: [feature] });
}

// …or a tab on an existing item (`{ section, item, after, before, tab }`).
export function addAdminFeatureTab(tab) {
  preloadAdminFeatures({ tabs: [tab] });
}

function preloadAdminFeatures({ features = [], tabs = [] }) {
  const data = PreloadStore.get("adminFeatures") ?? {};
  PreloadStore.store("adminFeatures", {
    ...data,
    features: [...(data.features ?? []), ...features],
    tabs: [...(data.tabs ?? []), ...tabs],
  });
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
