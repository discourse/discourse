import normalizeApiKeyFilters from "discourse/admin/lib/normalize-api-key-filters";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminApiKeysIndexRoute extends DiscourseRoute {
  queryParams = {
    username: { refreshModel: true },
    created_by_id: { refreshModel: true },
    created_from: { refreshModel: true },
    created_through: { refreshModel: true },
  };

  titleToken() {
    return i18n("admin.config.api_keys.title");
  }

  model(params) {
    return this.store.findAll("api-key", normalizeApiKeyFilters(params));
  }

  resetController(controller, isExiting) {
    if (isExiting) {
      controller.setProperties({
        created_by_id: null,
        created_from: null,
        created_through: null,
      });
    }
  }
}
