import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { i18n } from "discourse-i18n";

export default class AdminHistoryRoute extends AdminNewNavigationRoute {
  allowModerators = true;

  titleToken() {
    return i18n("admin.new_navigation.recent_activity.title");
  }
}
