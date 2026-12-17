import { service } from "@ember/service";
import AdminDashboardRoute from "discourse/admin/routes/admin/dashboard";

// The dashboard at /admin/dashboard, for the `admin_new_navigation` upcoming
// change. It shares the dashboard's controller and template.
export default class AdminDashboardPageRoute extends AdminDashboardRoute {
  @service router;

  controllerName = "admin.dashboard";

  get showsHome() {
    return false;
  }

  beforeModel() {
    if (!super.showsHome) {
      this.router.replaceWith("admin.dashboard");
    }
  }
}
