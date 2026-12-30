import { scrollTop } from "discourse/lib/scroll-top";
import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";

// /admin is Home for all staff; the dashboard lives at /admin/dashboard.
export default class AdminDashboardRoute extends DiscourseRoute {
  titleToken() {
    return i18n("admin.new_navigation.home.title");
  }

  activate() {
    scrollTop();
  }
}
