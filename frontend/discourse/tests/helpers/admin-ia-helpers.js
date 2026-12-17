import {
  addAdminFeature,
  resetAdminFeatures,
} from "discourse/lib/admin-ia-plugin-features";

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

export function setupPluginFeatures(hooks) {
  hooks.beforeEach(() => {
    addAdminFeature(chatFeature());
    addAdminFeature(translationShortcut());
  });
  hooks.afterEach(() => resetAdminFeatures());
}
