import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { ajax } from "discourse/lib/ajax";
import { i18n } from "discourse-i18n";

export default class AdminMcpAccessNewRoute extends AdminNewNavigationRoute {
  model() {
    return ajax("/admin/mcp/access.json");
  }

  titleToken() {
    return i18n("admin.config.mcp.title");
  }
}
