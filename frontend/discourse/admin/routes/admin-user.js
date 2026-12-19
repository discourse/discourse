import { get } from "@ember/object";
import AdminUser from "discourse/admin/models/admin-user";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminUserRoute extends DiscourseRoute {
  serialize(model) {
    return {
      user_id: model.get("id"),
      username: model.get("username").toLowerCase(),
    };
  }

  /**
   * @param {{ user_id: string | number }} params
   * @returns {Promise<import("discourse/admin/models/admin-user").default>}
   */
  model(params) {
    return AdminUser.find(get(params, "user_id"));
  }

  afterModel(adminUser) {
    return adminUser.loadDetails().then(function () {
      adminUser.setOriginalTrustLevel();
      return adminUser;
    });
  }

  titleToken() {
    return i18n("admin.config.users.title");
  }
}
