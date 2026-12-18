import Modifier from "ember-modifier";
import getURL from "discourse/lib/get-url";

// Rewrites the href of server-rendered `{{setting:foo}}` links so they open
// All settings filtered to the setting. The server emits today's site
// settings page as the fallback URL.
export default class LinkifySettingLinks extends Modifier {
  modify(element, [description]) {
    if (!description) {
      return;
    }

    element
      .querySelectorAll("a.site-setting-link[data-setting-name]")
      .forEach((anchor) => {
        const name = anchor.dataset.settingName;
        anchor.setAttribute(
          "href",
          getURL(`/admin/all-settings?filter=${encodeURIComponent(name)}`)
        );
      });
  }
}
