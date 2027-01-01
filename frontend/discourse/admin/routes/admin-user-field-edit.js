import { service } from "@ember/service";
import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { i18n } from "discourse-i18n";

export default class AdminUserFieldEditRoute extends AdminNewNavigationRoute {
  @service store;

  model(params) {
    return this.store.find("user-field", params.id);
  }

  titleToken() {
    return i18n("admin.user_fields.edit_header");
  }
}
