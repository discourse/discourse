import { tracked } from "@glimmer/tracking";
import {
  addAdminFeature,
  resetAdminFeatures,
} from "discourse/lib/admin-ia-plugin-features";
import PreloadStore from "discourse/lib/preload-store";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

// Features like the ones bundled plugins declare in config/admin_features.yml
// (preloaded as `adminFeatures`), for tests that need a plugin's feature.
export const chatFeature = () => ({
  section: "talk-together",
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
    canonicalSection: "member-experience",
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

export function setupTabSettings(hooks, more = {}) {
  hooks.beforeEach(() =>
    PreloadStore.store("adminTabSettings", { ...tabSettings(), ...more })
  );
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

// Answers the site settings endpoint with the settings a request names.
// `overrides` gives a setting its type, value or name; `null` means the site
// doesn't have it. Returns the list of requests made.
export function stubSiteSettings(overrides = {}) {
  const requests = [];
  pretender.get("/admin/config/site_settings.json", ({ queryParams }) => {
    const names = [
      queryParams["filter_names[]"] ?? queryParams.filter_names ?? [],
    ].flat();
    requests.push(names);
    return response({
      site_settings: names
        .filter((name) => overrides[name] !== null)
        .map((name) => ({
          setting: name,
          humanized_name: name.replaceAll("_", " "),
          description: `${name} description`,
          default: "",
          value: "",
          type: "string",
          category: "required",
          ...overrides[name],
        })),
    });
  });
  return requests;
}
