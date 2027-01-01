import { service } from "@ember/service";
import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { i18n } from "discourse-i18n";

export default class AdminPermalinkRoute extends AdminNewNavigationRoute {
  @service store;

  model(params) {
    return this.store.find("permalink", params.permalink_id);
  }

  titleToken() {
    return i18n("admin.config.permalinks.title");
  }
}
