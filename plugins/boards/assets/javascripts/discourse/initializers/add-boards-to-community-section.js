import { withPluginApi } from "discourse/lib/plugin-api";
import PreloadStore from "discourse/lib/preload-store";
import { i18n } from "discourse-i18n";

const BOARDS_PANEL = "boards";

export default {
  name: "add-boards-to-community-section",

  initialize(container) {
    const siteSettings = container.lookup("service:site-settings");
    if (!siteSettings.boards_enabled) {
      return;
    }

    const currentUser = container.lookup("service:current-user");

    withPluginApi((api) => {
      api.registerMobileFooterTab({
        key: BOARDS_PANEL,
        label: "boards.manage.title",
      });

      if (currentUser) {
        if (!currentUser.can_manage_boards && !currentUser.can_see_any_boards) {
          return;
        }
      } else if (!PreloadStore.get("boards:visibility")?.can_see_any_boards) {
        return;
      }

      const label = i18n("boards.manage.title");
      api.addCommunitySectionLink({
        name: "boards",
        route: "boards",
        icon: "table-columns",
        text: label,
        title: label,
      });

      api.addSidebarPanel(
        (BaseCustomSidebarPanel) =>
          class BoardsSidebarPanel extends BaseCustomSidebarPanel {
            hidden = true;
            key = BOARDS_PANEL;

            get mobileTab() {
              return {
                label,
                icon: "table-columns",
                url: "/boards",
                ownsRoute: ({ name }) =>
                  name === "boards" || name.startsWith("boardsBoard"),
                isNestedRoute: ({ name }) => name !== "boards",
              };
            }
          }
      );
    });
  },
};
