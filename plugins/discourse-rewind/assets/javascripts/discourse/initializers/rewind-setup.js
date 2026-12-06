import getURL from "discourse/lib/get-url";
import { withPluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";

export default {
  name: "discourse-rewind-setup",

  initialize(container) {
    this.siteSettings = container.lookup("service:site-settings");
    this.currentUser = container.lookup("service:current-user");
    this.rewind = container.lookup("service:rewind");

    if (!this.currentUser) {
      return;
    }

    withPluginApi((api) => {
      api.addUserNavSidebarLink("preferences", {
        name: "preferences-rewind",
        route: "preferences.rewind",
        label: "discourse_rewind.title",
        icon: "repeat",
        // Same conditions as `RewindPreferencesNav` in the horizontal nav: the
        // site setting gates the tab so it does not vanish when a user turns
        // rewind off for themselves.
        displayed: ({ siteSettings, user }) =>
          siteSettings.discourse_rewind_enabled && !!user?.is_rewind_active,
      });

      if (this.rewind.enabled) {
        api.addUserNavSidebarLink("activity", {
          name: "activity-rewind",
          route: "userActivity.rewind",
          label: "discourse_rewind.title",
          icon: "repeat",
          displayed: ({ user }) => !!user?.is_rewind_active,
        });

        if (this.rewind.active) {
          api.addQuickAccessProfileItem({
            icon: "repeat",
            href: getURL("/my/activity/rewind"),
            content: i18n("discourse_rewind.profile_link", {
              rewindYear: this.rewind.fetchRewindYear,
            }),
          });
        }
      }
    });
  },
};
