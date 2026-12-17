import { service } from "@ember/service";
import DiscourseRoute from "discourse/routes/discourse";

// Spike: pages of the `admin_new_navigation` upcoming change. They are for
// admins with the change on; moderators keep today's admin.
export default class AdminNewNavigationRoute extends DiscourseRoute {
  @service currentUser;
  @service router;
  @service siteSettings;

  beforeModel() {
    if (!this.currentUser?.admin || !this.siteSettings.admin_new_navigation) {
      this.router.replaceWith("admin.dashboard");
    }
  }
}
