import { setupUserBadges } from "discourse/admin/lib/admin-user-badges";
import AdminUserPageRoute from "discourse/admin/routes/admin-user-page";
import UserBadge from "discourse/models/user-badge";

// Today's user badges page (adminUser.badges) under the All users tab. Its
// model is the user, as on the user's page, so links can pass the user.
export default class AdminUserBadgesPageRoute extends AdminUserPageRoute {
  #userBadges;

  async afterModel(user) {
    await super.afterModel(user);
    this.#userBadges = await UserBadge.findByUsername(user.username);
  }

  setupController(controller, user) {
    return setupUserBadges(controller, user, this.#userBadges);
  }
}
