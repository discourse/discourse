import { applyLocalDates } from "discourse/lib/local-dates";
import { withPluginApi } from "discourse/lib/plugin-api";
import { decorateSpoilers } from "discourse/plugins/spoiler-alert/lib/apply-spoiler" with {
  discourseImport: "optional",
};

export default {
  name: "chat-plugin-decorators",

  initializeWithPluginApi(api, siteSettings) {
    api.decorateChatMessage(
      (element) => {
        applyLocalDates(
          element.querySelectorAll(".discourse-local-date"),
          siteSettings
        );
      },
      {
        id: "local-dates",
      }
    );

    if (siteSettings.spoiler_enabled && decorateSpoilers) {
      api.decorateChatMessage(decorateSpoilers, { id: "spoiler" });
    }
  },

  initialize(container) {
    if (container.lookup("service:chat").userCanChat) {
      const siteSettings = container.lookup("service:site-settings");
      withPluginApi((api) => {
        this.initializeWithPluginApi(api, siteSettings);
      });
    }
  },
};
