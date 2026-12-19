import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { i18n } from "discourse-i18n";

export default class AdminWebHookEditRoute extends AdminNewNavigationRoute {
  model(params) {
    return this.store.find("web-hook", params.web_hook_id);
  }

  titleToken() {
    return i18n("admin.config.webhooks.title");
  }
}
