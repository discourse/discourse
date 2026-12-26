import Helper from "@ember/component/helper";
import { service } from "@ember/service";
import { adminPageRoute } from "discourse/admin/lib/admin-detail-routes";

// For links to one of today's admin pages whose page under a feature tab takes
// the same models (a user's page): the route to name (see `adminPageRoute`).
export default class AdminPageRouteName extends Helper {
  @service siteSettings;

  compute([routeName]) {
    return adminPageRoute(routeName, [], this.siteSettings).route;
  }
}
