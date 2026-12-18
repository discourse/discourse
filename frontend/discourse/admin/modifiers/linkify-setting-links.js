import { service } from "@ember/service";
import Modifier from "ember-modifier";
import getURL from "discourse/lib/get-url";

// Rewrites the href of server-rendered `{{setting:foo}}` links so they point at
// the setting's actual config page instead of the generic all-settings page.
// The server can only emit the fallback URL because the area/category -> page
// mapping lives in the client nav map; the metadata it knows is passed through
// data attributes on the anchor.
export default class LinkifySettingLinks extends Modifier {
  @service adminSearchDataSource;
  @service currentUser;
  @service siteSettings;

  // Spike: with the `admin_new_navigation` upcoming change, a setting link
  // opens All settings filtered to it.
  get #usesAllSettings() {
    return this.siteSettings.admin_new_navigation && this.currentUser?.admin;
  }

  modify(element, [description]) {
    if (!description) {
      return;
    }

    element
      .querySelectorAll("a.site-setting-link[data-setting-name]")
      .forEach((anchor) => {
        const name = anchor.dataset.settingName;
        if (this.#usesAllSettings) {
          anchor.setAttribute(
            "href",
            getURL(`/admin/all-settings?filter=${encodeURIComponent(name)}`)
          );
          return;
        }

        const url = this.adminSearchDataSource.urlForSetting({
          setting: name,
          primaryArea: anchor.dataset.settingArea,
          category: anchor.dataset.settingCategory,
          plugin: anchor.dataset.settingPlugin,
        });

        if (url) {
          anchor.setAttribute("href", url);
        }
      });
  }
}
