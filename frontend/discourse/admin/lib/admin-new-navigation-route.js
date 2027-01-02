import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";

// Pages of the admin navigation (Home, features, History…). Admin-only
// unless a route allows moderators (who then see only what they can use).
export default class AdminNewNavigationRoute extends DiscourseRoute {
  @service currentUser;
  @service router;

  allowModerators = false;

  get allowed() {
    const user = this.currentUser;
    return Boolean(user?.admin || (this.allowModerators && user?.moderator));
  }

  beforeModel() {
    if (!this.allowed) {
      this.router.replaceWith("admin.dashboard");
    }
  }
}
