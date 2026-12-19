import { get } from "@ember/object";
import { service } from "@ember/service";
import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import Badge from "discourse/models/badge";
import { i18n } from "discourse-i18n";

export default class AdminBadgeRoute extends AdminNewNavigationRoute {
  @service adminBadges;

  serialize(model) {
    return { badge_id: get(model, "id") || "new" };
  }

  async model(params) {
    await this.adminBadges.fetchBadges();

    if (params.badge_id === "new") {
      return Badge.create({
        name: i18n("admin.badges.new_badge"),
        enabled: true,
        badge_type_id: this.adminBadges.badgeTypes[0].id,
        badge_grouping_id: this.adminBadges.badgeGroupings[0].id,
        trigger: this.adminBadges.badgeTriggers[0].id,
      });
    }

    return this.adminBadges.badges.find(
      (value) => value.id === parseInt(params.badge_id, 10)
    );
  }

  titleToken() {
    return i18n("admin.config.badges.title");
  }
}
