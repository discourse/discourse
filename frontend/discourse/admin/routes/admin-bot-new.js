import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { loadApiKeyScopes } from "discourse/admin/lib/api-key-scopes";
import { ajax } from "discourse/lib/ajax";
import { i18n } from "discourse-i18n";

export default class AdminBotNewRoute extends AdminNewNavigationRoute {
  // Back returns to Bots with the username search the admin came from, and
  // no other filters (the tab's query params would otherwise stick).
  async model(params, transition) {
    const from = transition.from?.queryParams;
    const backQuery = {
      list: "bots",
      username: from?.list === "bots" ? (from.username ?? null) : null,
      filter: null,
      order: null,
      asc: null,
      account_type: null,
      activation: null,
    };
    const defaults = await ajax("/admin/users/bots/new.json");
    const apiKeyScopes = await loadApiKeyScopes();
    return { ...defaults, apiKeyScopes, backQuery };
  }

  titleToken() {
    return i18n("admin.users.bots.new");
  }
}
