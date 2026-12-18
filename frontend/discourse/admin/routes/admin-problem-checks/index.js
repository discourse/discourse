import Route from "@ember/routing/route";
import { service } from "@ember/service";

// The checks list lives in Advanced › Problem checks › Checks.
export default class AdminProblemChecksIndexRoute extends Route {
  @service router;

  beforeModel() {
    this.router.replaceWith(
      "adminFeatures.item.tab",
      "advanced",
      "problem-checks",
      "checks"
    );
  }
}
