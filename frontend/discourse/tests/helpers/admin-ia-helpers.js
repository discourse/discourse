import { tracked } from "@glimmer/tracking";
import {
  resetAdminFeatures,
  settingLevels,
} from "discourse/lib/admin-ia-plugin-features";
import PreloadStore from "discourse/lib/preload-store";
import pretender, { response } from "discourse/tests/helpers/create-pretender";

// Adds what a plugin's config/admin_features.yml declares to the admin
// navigation the server sends (`adminIa`), right after `after` or before
// `before` (AdminFeatureData places them; its spec covers the rules): a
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
  store({ ...data, features: inserted(data.features, feature, after, before) });
}

// …or a section of its own (`{ id, icon }`), after core's…
export function addAdminSection(section) {
  const data = PreloadStore.get("adminIa");
  store({
    ...data,
    sections: [...data.sections, { plugin: "test-plugin", ...section }],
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
            tabs: inserted(feature.tabs ?? [], placedTab, after, before),
          }
        : feature
    ),
  });
}

const entryId = (entry) => entry.item?.id ?? entry.id;

function inserted(list, entry, after, before) {
  const index = list.findIndex((x) => entryId(x) === (before ?? after));
  const at = index === -1 ? list.length : index + (before ? 0 : 1);
  return list.toSpliced(at, 0, entry);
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
  section: "community",
  after: "tags",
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
    canonicalSection: "members",
    canonicalTab: "languages",
  },
  tabs: [],
});

// A few core tabs' settings as site_settings.yml places them (preloaded as
// `adminTabSettings`).
export const tabSettings = () => ({
  "logo/logo": {
    common: ["logo_small", "logo"],
    advanced: ["digest_logo"],
  },
  "posting/posting": { legacy: ["title_prettify", "allow_uppercase_posts"] },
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

// A feature's URL, or one of its tabs'.
export function adminFeatureUrl(item, tab) {
  return tab ? `/admin/features/${item}/${tab}` : `/admin/features/${item}`;
}

// The requests an admin's feature pages make that the fixtures don't answer.
export function stubAdminFeatureRequests(server, helper) {
  server.get("/admin/search/all.json", () =>
    helper.response({
      settings: [],
      themes_and_components: [],
      reports: [],
      upcoming_changes: [],
    })
  );
  server.get("/admin/config/site_settings.json", () =>
    helper.response({ site_settings: [] })
  );
  server.get("/admin/site_settings.json", () =>
    helper.response({ site_settings: [] })
  );
  server.get("/admin/api/keys", () => helper.response({ keys: [] }));
  server.get("/admin/themes", () =>
    helper.response({
      themes: [
        {
          id: 43,
          name: "Local theme",
          component: false,
          enabled: true,
          supported: true,
          settings: [],
          theme_fields: [],
          child_themes: [],
          parent_themes: [],
        },
      ],
    })
  );
}
