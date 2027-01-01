import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { scrollTop } from "discourse/lib/scroll-top";
import { i18n } from "discourse-i18n";

// Today's dashboard while the new admin navigation makes /admin Home.
export default class AdminDashboardRoute extends AdminNewNavigationRoute {
  allowModerators = true;

  titleToken() {
    return i18n("admin.config.dashboard.title");
  }

  activate() {
    scrollTop();
  }
}
