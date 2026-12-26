import Controller from "@ember/controller";
import { service } from "@ember/service";
import { adminPageRoute } from "discourse/admin/lib/admin-detail-routes";

export default class AdminUserTl3RequirementsController extends Controller {
  @service siteSettings;

  // The user's page: under the All users tab while the new navigation is on.
  get userRoute() {
    return adminPageRoute("adminUser", [], this.siteSettings).route;
  }
}
