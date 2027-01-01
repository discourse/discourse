import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { ajax } from "discourse/lib/ajax";
import { i18n } from "discourse-i18n";

export default class AdminMcpAccessEditRoute extends AdminNewNavigationRoute {
  async model({ group_id }) {
    const model = await ajax("/admin/mcp/access.json");
    model.access_rule = model.access_rules.find(
      (rule) => rule.group_id.toString() === group_id
    );
    return model;
  }

  titleToken() {
    return i18n("admin.config.mcp.title");
  }
}
