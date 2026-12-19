import PreloadStore from "discourse/lib/preload-store";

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
  hooks.afterEach(() => PreloadStore.remove("adminTabSettings"));
}
