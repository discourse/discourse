import { service } from "@ember/service";
import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { i18n } from "discourse-i18n";

export default class AdminHistoryRoute extends AdminNewNavigationRoute {
  @service adminFeaturesHistory;

  allowModerators = true;

  async model() {
    await this.adminFeaturesHistory.load();
  }

  titleToken() {
    return i18n("admin.new_navigation.history.title");
  }
}
