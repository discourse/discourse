import { get } from "@ember/object";
import { service } from "@ember/service";
import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import AdminUser from "discourse/admin/models/admin-user";

// Today's user page (adminUser.index) under the All users tab.
export default class AdminUserPageRoute extends AdminNewNavigationRoute {
  @service site;

  allowModerators = true;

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
    return this.currentModel.username;
  }

  setupController(controller, model) {
    controller.setProperties({
      originalPrimaryGroupId: model.primary_group_id,
      availableGroups: this.site.groups.filter((group) => !group.automatic),
      customGroupIdsBuffer: model.customGroups.map((group) => group.id),
      ssoExternalEmail: null,
      ssoLastPayload: null,
      model,
    });
  }
}
