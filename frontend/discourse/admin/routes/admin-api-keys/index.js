import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminApiKeysIndexRoute extends DiscourseRoute {
  queryParams = {
    username: { refreshModel: true },
  };

  titleToken() {
    return i18n("admin.config.api_keys.title");
  }

  model({ username }) {
    const filteredUsername = username?.trim() || null;

    return this.store.findAll(
      "api-key",
      filteredUsername ? { username: filteredUsername } : undefined
    );
  }
}
