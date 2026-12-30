import { scrollTop } from "discourse/lib/scroll-top";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

// /admin is Home for all staff, with the dashboard on it; the dashboard also
// has its own page at /admin/dashboard.
export default class AdminDashboardRoute extends DiscourseRoute {
  queryParams = {
    range: { replace: true },
    start_date: { replace: true },
    end_date: { replace: true },
  };

  titleToken() {
    return i18n("admin.new_navigation.home.title");
  }

  activate() {
    scrollTop();
  }

  resetController(controller, isExiting) {
    if (isExiting) {
      controller.changeDashboardQueryParams({});
    }
  }
}
