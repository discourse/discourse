import normalizeApiKeyFilters from "discourse/admin/lib/normalize-api-key-filters";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminApiKeysIndexRoute extends DiscourseRoute {
  queryParams = {
    username: { refreshModel: true },
    order: { refreshModel: true },
    asc: { refreshModel: true },
    created_by_id: { refreshModel: true },
    created_from: { refreshModel: true },
    created_through: { refreshModel: true },
    uses_default: { refreshModel: true },
  };

  titleToken() {
    return i18n("admin.config.api_keys.title");
  }

  model({ order, asc, ...filters }) {
    const params = normalizeApiKeyFilters(filters);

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

  resetController(controller, isExiting) {
    if (isExiting) {
      controller.setProperties({
        created_by_id: null,
        created_from: null,
        created_through: null,
        uses_default: null,
      });
    }
  }
}
