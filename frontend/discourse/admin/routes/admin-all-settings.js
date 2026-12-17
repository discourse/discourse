import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { i18n } from "discourse-i18n";

export default class AdminAllSettingsRoute extends AdminNewNavigationRoute {
  titleToken() {
    return i18n("admin.new_navigation.all_settings.title");
  }
}
