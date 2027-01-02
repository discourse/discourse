import { withPluginApi } from "discourse/lib/plugin-api";
import BlogThemesTab from "../components/blog-themes-tab.gjs";

export default {
  name: "discourse-blog-themes-tab",

  initialize(container) {
    if (!container.lookup("service:current-user")?.admin) {
      return;
    }
    withPluginApi((api) =>
      api.registerAdminFeatureTabComponent(
        "themes/blog-themes",
        BlogThemesTab,
        {
          embedsPage: true,
        }
      )
    );
  },
};
