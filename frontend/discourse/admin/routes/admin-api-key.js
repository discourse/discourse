import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { i18n } from "discourse-i18n";

export default class AdminApiKeyRoute extends AdminNewNavigationRoute {
  model(params) {
    return this.store.find("api-key", params.api_key_id);
  }

  titleToken() {
    return i18n("admin.config.api_keys.title");
  }
}
