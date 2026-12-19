import { service } from "@ember/service";
import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";
import { i18n } from "discourse-i18n";

export default class AdminBadgeAwardRoute extends AdminNewNavigationRoute {
  @service adminBadges;

  async model(params) {
    await this.adminBadges.fetchBadges();

    if (params.badge_id === "new") {
      return;
    }

    return this.adminBadges.badges.find(
      (value) => value.id === parseInt(params.badge_id, 10)
    );
  }

  titleToken() {
    return i18n("admin.badges.mass_award.title");
  }
}
