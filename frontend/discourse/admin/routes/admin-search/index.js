import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";

// Today's "Search everything" page: the command center (mod+/) searches
// pages, and All settings searches settings.
export default class AdminSearchIndexRoute extends DiscourseRoute {
  @service router;

  beforeModel(transition) {
    const { filter } = transition.to.queryParams;
    this.router.replaceWith("adminAllSettings", { queryParams: { filter } });
  }
}
