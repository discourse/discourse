import { service } from "@ember/service";
import { scrollTop } from "discourse/lib/scroll-top";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

export default class AdminDashboardRoute extends DiscourseRoute {
  @service currentUser;
  @service siteSettings;

  // With the `admin_new_navigation` upcoming change, /admin is Home and the
  // dashboard moves to /admin/dashboard.
  get showsHome() {
    return Boolean(
      this.siteSettings.admin_new_navigation && this.currentUser?.admin
    );
  }

  titleToken() {
    return this.showsHome
      ? i18n("admin.new_navigation.home.title")
      : i18n("admin.config.dashboard.title");
  }

  activate() {
    scrollTop();
  }

  setupController(controller) {
    super.setupController(...arguments);

    controller.set("showsHome", this.showsHome);
    if (!this.showsHome) {
      controller.fetchSections();
    }
  }
}
