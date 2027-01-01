import { service } from "@ember/service";
import { scrollTop } from "discourse/lib/scroll-top";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

// While the new admin navigation is on, /admin is Home and the dashboard
// moves to /admin/dashboard (adminDashboard).
export default class AdminDashboardRoute extends DiscourseRoute {
  @service siteSettings;

  get showsHome() {
    return Boolean(this.siteSettings.admin_new_navigation);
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
  }
}
