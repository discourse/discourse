import AdminNewNavigationRoute from "discourse/admin/lib/admin-new-navigation-route";

export default class AdminHistoryRoute extends AdminNewNavigationRoute {
  allowModerators = true;
}
