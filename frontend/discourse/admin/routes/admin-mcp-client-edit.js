import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { ajax } from "discourse/lib/ajax";
import { i18n } from "discourse-i18n";

export default class AdminMcpClientEditRoute extends AdminNewNavigationRoute {
  model({ id }) {
    return ajax(`/admin/mcp/clients/${id}.json`);
  }

  titleToken() {
    return i18n("admin.config.mcp.clients.edit");
  }
}
