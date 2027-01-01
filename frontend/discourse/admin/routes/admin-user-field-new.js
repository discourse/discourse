import { service } from "@ember/service";
import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { i18n } from "discourse-i18n";

const DEFAULT_VALUES = {
  field_type: "text",
  requirement: "optional",
  show_on_signup: true,
};

export default class AdminUserFieldNewRoute extends AdminNewNavigationRoute {
  @service store;

  async model() {
    return this.store.createRecord("user-field", { ...DEFAULT_VALUES });
  }

  titleToken() {
    return i18n("admin.user_fields.new_header");
  }
}
