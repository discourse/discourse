import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { i18n } from "discourse-i18n";

export default class AdminExploreRoute extends AdminNewNavigationRoute {
  allowModerators = true;

  titleToken() {
    return i18n("admin.new_navigation.explore_page.title");
  }
}
