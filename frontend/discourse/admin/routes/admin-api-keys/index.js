import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminApiKeysIndexRoute extends DiscourseRoute {
  queryParams = {
    username: { refreshModel: true },
    order: { refreshModel: true },
    asc: { refreshModel: true },
  };

  titleToken() {
    return i18n("admin.config.api_keys.title");
  }

  model({ username, order, asc }) {
    const params = {};
    const filteredUsername = username?.trim() || null;

    if (filteredUsername) {
      params.username = filteredUsername;
    }

    if (order === "created_at" || order === "last_used_at") {
      params.order = order;
    }

    if (asc === true || asc === "true") {
      params.asc = true;
    }

    return this.store.findAll(
      "api-key",
      Object.keys(params).length ? params : undefined
    );
  }
}
