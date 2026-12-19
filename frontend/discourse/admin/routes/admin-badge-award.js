import { service } from "@ember/service";
import Route from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminBadgeAwardRoute extends Route {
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
    return i18n("admin.config.badges.title");
  }
}
