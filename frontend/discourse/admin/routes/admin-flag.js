import { service } from "@ember/service";
import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { i18n } from "discourse-i18n";

export default class AdminFlagRoute extends AdminNewNavigationRoute {
  @service site;

  model(params) {
    return this.site.flagTypes.find(
      (value) => value.id === parseInt(params.flag_id, 10)
    );
  }

  titleToken() {
    return i18n("admin.config_areas.flags.edit_header");
  }
}
