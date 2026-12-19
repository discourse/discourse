import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { i18n } from "discourse-i18n";

export default class AdminWebHookNewRoute extends AdminNewNavigationRoute {
  model() {
    return this.store.createRecord("web-hook");
  }

  titleToken() {
    return i18n("admin.config.webhooks.title");
  }
}
