import Route from "@ember/routing/route";
import { service } from "@ember/service";

// The badges list lives in Recognition › Badges.
export default class AdminBadgesIndexRoute extends Route {
  @service router;

  beforeModel() {
    this.router.replaceWith(
      "adminFeatures.item.tab",
      "recognition",
      "badges",
      "badges"
    );
  }
}
