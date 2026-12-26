import { setupUserBadges } from "discourse/admin/lib/admin-user-badges";
import UserBadge from "discourse/models/user-badge";
import DiscourseRoute from "discourse/routes/discourse";

export default class AdminUserBadgesRoute extends DiscourseRoute {
  model() {
    const username = this.modelFor("adminUser").get("username");
    return UserBadge.findByUsername(username);
  }

  setupController(controller, model) {
    return setupUserBadges(controller, this.modelFor("adminUser"), model);
  }
}
