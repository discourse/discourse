import { service } from "@ember/service";
import { leaveNewNavigationPage } from "discourse/admin/lib/admin-new-navigation-route";
import AdminReportsShowRoute from "discourse/admin/routes/admin-reports/show";
import { i18n } from "discourse-i18n";

// Today's report page (adminReports.show) under the Reports tab.
export default class AdminReportRoute extends AdminReportsShowRoute {
  @service currentUser;
  @service siteSettings;

  titleToken() {
    return i18n("admin.config.reports.title");
  }

  beforeModel(transition) {
    return (
      leaveNewNavigationPage(
        {
          currentUser: this.currentUser,
          router: this.router,
          siteSettings: this.siteSettings,
        },
        transition,
        true
      ) ?? super.beforeModel(transition)
    );
  }

  setupController(controller, model) {
    super.setupController(controller, model);

    if (!this.backLink) {
      controller.setBackLink({
        route: "adminFeatures.item.tab",
        models: ["analytics", "reports", "reports"],
        label: "admin.reports.back",
      });
    }
  }
}
