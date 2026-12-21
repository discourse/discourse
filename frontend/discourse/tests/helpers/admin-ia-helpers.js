import { adminIaSections } from "discourse/admin/lib/admin-ia-registry";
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

// A feature's URL, or one of its tabs', found in the registry as admins see
// it.
export function adminFeatureUrl(item, tab) {
  const section = adminIaSections().find((s) =>
    s.items.some((i) => i.id === item && !i.shortcut)
  );
  const path = `/admin/features/${section.id}/${item}`;
  return tab ? `${path}/${tab}` : path;
}
